import Foundation
import CloudKit
import CryptoKit
import OSLog

/// Uploads a vault's existing ciphertext to the user's private CloudKit
/// database, along with the vault master key sealed under their recovery key.
///
/// Sync is driven manually rather than automatically. Vault files are written
/// with `FileProtectionType.complete`, so they are unreadable whenever the
/// device is locked; a background sync would spend its life failing to open
/// them. Uploads therefore run while the app is in the foreground and the
/// vault is unlocked, which also matches the "Back Up Now" affordance.
actor CloudBackupService {
    static let shared = CloudBackupService()

    /// Small enough that `handleSent` can tick the file count before the
    /// next batch. A single batch of every vault file looked frozen at 0.
    private static let maximumRecordsPerBatch = 8

    private let container: CKContainer
    private var engine: CKSyncEngine?
    /// Maps a CloudKit record name to the archive entry it carries, so the
    /// batch provider can find the file to attach.
    private var entryIndex: [String: VaultArchiveEntry] = [:]
    private var pathsByKind: [VaultKind: VaultPaths] = [:]
    private var stagedPartDirectories: Set<URL> = []
    private var status: CloudBackupStatus?
    /// Set when a record cannot be built (usually a hash failure). The
    /// sync-engine batch callback cannot throw, so we surface it after
    /// `sendChanges()` returns.
    private var recordBuildError: (any Error)?
    /// Recovery-wrapped keys collected during enable, applied to meta
    /// records after the files have been hashed on the way out.
    private var pendingEnableMeta: [VaultKind: (wrappedVMK: Data, vmk: SymmetricKey)] = [:]

    private let log = Logger(subsystem: "com.filesafe.calc", category: "CloudBackup")

    init(container: CKContainer = CKContainer(identifier: CloudBackupSchema.containerIdentifier)) {
        self.container = container
    }

    /// Connects the observable state the backup screens render.
    func attach(status: CloudBackupStatus) {
        self.status = status
    }

    // MARK: - Availability

    private func beginProgress(entries: [VaultArchiveEntry]) async {
        guard let status else { return }
        let files = entries.count { $0.role == .blob }
        let bytes = entries.reduce(Int64(0)) { $0 + $1.byteSize }
        await MainActor.run {
            status.reset(filesTotal: files, bytesTotal: bytes)
            status.phase = .transferring
        }
    }

    private func setPhase(_ phase: CloudBackupStatus.Phase) async {
        guard let status else { return }
        await MainActor.run {
            status.phase = phase
            if case .finished = phase { status.lastCompletedAt = Date() }
        }
    }

    private func finishProgress(_ phase: CloudBackupStatus.Phase) async {
        await setPhase(phase)
    }

    // MARK: - Enabling

    /// Seals each vault's master key under the recovery key and queues a full
    /// upload.
    ///
    /// - Parameter vaultMasterKeys: one entry per vault to back up. The decoy
    ///   vault's key has to be supplied by the caller, which is why the enable
    ///   flow asks for the decoy code once.
    func enableBackup(
        recoveryKey: RecoveryKey,
        vaultMasterKeys: [VaultKind: SymmetricKey],
        paths: [VaultKind: VaultPaths],
        crypto: CryptoEngine = .shared
    ) async throws {
        await setPhase(.preparing)
        recordBuildError = nil
        pendingEnableMeta.removeAll()
        do {
            try await CloudKitAccount.requireAvailable(container, log: log)

            pathsByKind = paths
            let engine = try await makeEngine()

            var pendingObjects: [CKSyncEngine.PendingRecordZoneChange] = []
            var pendingZones: [CKSyncEngine.PendingDatabaseChange] = []
            var allEntries: [VaultArchiveEntry] = []

            for (kind, vmk) in vaultMasterKeys {
                guard let vaultPaths = paths[kind] else { continue }
                pendingZones.append(.saveZone(CKRecordZone(zoneID: CloudBackupSchema.zoneID(for: kind))))

                let sealed = try await recoveryKey.wrap(vmk, using: crypto)
                pendingEnableMeta[kind] = (sealed, vmk)

                // Sizes only. Hashing 50+ GB here kept Preparing on screen
                // for minutes; each file is hashed when its record is built.
                let entries = try await VaultArchiveEnumerator.shared
                    .entries(for: vaultPaths, computeDigests: false)
                    .filter { CloudBackupSchema.isBackedUp($0.role) }

                for entry in entries {
                    let recordName = CloudBackupSchema.objectRecordName(for: entry)
                    entryIndex[recordName] = entry
                    pendingObjects.append(.saveRecord(CloudBackupSchema.objectRecordID(for: entry)))
                }
                allEntries.append(contentsOf: entries)
            }

            await beginProgress(entries: allEntries)

            if !pendingZones.isEmpty {
                engine.state.add(pendingDatabaseChanges: pendingZones)
                try await engine.sendChanges()
            }

            engine.state.add(pendingRecordZoneChanges: pendingObjects)
            try await engine.sendChanges()
            try throwIfRecordBuildFailed()

            for (kind, input) in pendingEnableMeta {
                try await stageMeta(
                    kind: kind,
                    recoveryWrappedVMK: input.wrappedVMK,
                    vmk: input.vmk,
                    crypto: crypto
                )
            }
            pendingEnableMeta.removeAll()
            engine.state.add(
                pendingRecordZoneChanges: vaultMasterKeys.keys.map {
                    .saveRecord(CloudBackupSchema.metaRecordID(for: $0))
                }
            )
            try await engine.sendChanges()
            await finishProgress(.finished)
        } catch is CancellationError {
            pendingEnableMeta.removeAll()
            await finishProgress(.idle)
            throw SecurityError.transferCancelled
        } catch {
            pendingEnableMeta.removeAll()
            await finishProgress(.failed(describe(error)))
            throw error
        }
    }

    /// Maps CloudKit failures onto messages that tell the user what to do.
    private func describe(_ error: Error) -> String {
        CloudKitAccount.userMessage(for: error)
    }

    /// Removes everything from iCloud by deleting the zones outright.
    func disableBackup(kinds: [VaultKind] = VaultKind.allCases) async throws {
        let engine = try await makeEngine()
        engine.state.add(
            pendingDatabaseChanges: kinds.map { .deleteZone(CloudBackupSchema.zoneID(for: $0)) }
        )
        try await engine.sendChanges()
        entryIndex.removeAll()
    }

    /// Re-enumerates each vault and queues whatever changed since last time.
    func backUpNow(paths: [VaultKind: VaultPaths]) async throws {
        await setPhase(.preparing)
        recordBuildError = nil
        do {
            try await CloudKitAccount.requireAvailable(container, log: log)
            pathsByKind = paths
            let engine = try await makeEngine()

            var pending: [CKSyncEngine.PendingRecordZoneChange] = []
            var liveRecordNames: Set<String> = []

            for (_, vaultPaths) in paths {
                let entries = try await VaultArchiveEnumerator.shared
                    .entries(for: vaultPaths, computeDigests: false)
                    .filter { CloudBackupSchema.isBackedUp($0.role) }

                for entry in entries {
                    let recordName = CloudBackupSchema.objectRecordName(for: entry)
                    liveRecordNames.insert(recordName)
                    if let previous = entryIndex[recordName],
                       previous.byteSize == entry.byteSize,
                       previous.sha256 != nil {
                        continue
                    }
                    entryIndex[recordName] = entry
                    pending.append(.saveRecord(CloudBackupSchema.objectRecordID(for: entry)))
                }
            }

            // Anything we previously uploaded that no longer exists locally was deleted.
            for (recordName, entry) in entryIndex where !liveRecordNames.contains(recordName) {
                pending.append(.deleteRecord(CloudBackupSchema.objectRecordID(for: entry)))
                entryIndex.removeValue(forKey: recordName)
            }

            await beginProgress(entries: Array(entryIndex.values))
            engine.state.add(pendingRecordZoneChanges: pending)
            try await engine.sendChanges()
            try throwIfRecordBuildFailed()

            try restageMetaManifests()
            engine.state.add(
                pendingRecordZoneChanges: paths.keys.map {
                    .saveRecord(CloudBackupSchema.metaRecordID(for: $0))
                }
            )
            try await engine.sendChanges()
            await finishProgress(.finished)
        } catch is CancellationError {
            await finishProgress(.idle)
            throw SecurityError.transferCancelled
        } catch {
            await finishProgress(.failed(describe(error)))
            throw error
        }
    }

    // MARK: - Engine lifecycle

    private func makeEngine() async throws -> CKSyncEngine {
        if let engine { return engine }

        var configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: CloudBackupStateStore.load(),
            delegate: self
        )
        // See the type comment: file protection makes unattended sync unreliable.
        configuration.automaticallySync = false

        let engine = CKSyncEngine(configuration)
        self.engine = engine
        return engine
    }

    // MARK: - Meta record staging

    private var stagedMeta: [VaultKind: (wrappedVMK: Data, manifestURL: URL, config: Data?)] = [:]

    private func throwIfRecordBuildFailed() throws {
        if let recordBuildError {
            self.recordBuildError = nil
            throw recordBuildError
        }
    }

    private func restageMetaManifests() throws {
        for (kind, staged) in stagedMeta {
            let entries = entryIndex.values.filter { $0.vaultKind == kind }
            let filtered = VaultArchiveManifest(entries: Array(entries))
            try JSONEncoder().encode(filtered).write(to: staged.manifestURL, options: [.atomic])
        }
    }

    private func stageMeta(
        kind: VaultKind,
        recoveryWrappedVMK: Data,
        vmk: SymmetricKey,
        crypto: CryptoEngine
    ) async throws {
        guard let vaultPaths = pathsByKind[kind] else { return }

        let filtered = VaultArchiveManifest(
            entries: entryIndex.values.filter { $0.vaultKind == kind }
        )

        let staging = try CloudBackupStaging.directory(for: kind)
        let manifestURL = staging.appendingPathComponent("archive-manifest.json")
        try JSONEncoder().encode(filtered).write(to: manifestURL, options: [.atomic])

        // Preferences travel only for the real vault; the decoy's are trivial
        // and its session is not unlocked during a backup.
        var encryptedConfig: Data?
        if kind == .primary {
            let subset = BackupConfigSubset(from: VaultConfig.load(from: vaultPaths))
            let plain = try JSONEncoder().encode(subset)
            let key = HKDF<SHA256>.deriveKey(
                inputKeyMaterial: vmk,
                salt: Data("Calc.FEK.v1".utf8),
                info: Data(BackupConfigSubset.keyID.uuidString.utf8),
                outputByteCount: 32
            )
            encryptedConfig = try await crypto.encrypt(plain, using: key)
        }

        stagedMeta[kind] = (recoveryWrappedVMK, manifestURL, encryptedConfig)
    }

    // MARK: - Record construction

    private func makeRecord(for recordID: CKRecord.ID) -> CKRecord? {
        guard let kind = CloudBackupSchema.vaultKind(for: recordID.zoneID) else { return nil }

        if recordID.recordName == CloudBackupSchema.metaRecordName {
            return makeMetaRecord(kind: kind, recordID: recordID)
        }
        // Parts are produced alongside their parent object, never on their own.
        guard !recordID.recordName.contains("#") else { return nil }
        return makeObjectRecord(recordID: recordID, kind: kind)
    }

    private func makeMetaRecord(kind: VaultKind, recordID: CKRecord.ID) -> CKRecord? {
        guard let staged = stagedMeta[kind] else { return nil }

        let record = CKRecord(recordType: CloudBackupSchema.RecordType.meta, recordID: recordID)
        record[CloudBackupSchema.MetaField.schemaVersion] = CloudBackupSchema.version as CKRecordValue
        record[CloudBackupSchema.MetaField.recoveryWrappedVMK] = staged.wrappedVMK as CKRecordValue
        record[CloudBackupSchema.MetaField.archiveManifest] = CKAsset(fileURL: staged.manifestURL)
        record[CloudBackupSchema.MetaField.updatedAt] = Date() as CKRecordValue
        if let config = staged.config {
            record[CloudBackupSchema.MetaField.encryptedConfig] = config as CKRecordValue
        }

        let entries = entryIndex.values.filter { $0.vaultKind == kind }
        record[CloudBackupSchema.MetaField.itemCount] =
            entries.count { $0.role == .blob } as CKRecordValue
        record[CloudBackupSchema.MetaField.totalBytes] =
            entries.reduce(Int64(0)) { $0 + $1.byteSize } as CKRecordValue
        record[CloudBackupSchema.MetaField.archiveDigest] =
            VaultArchiveManifest(entries: Array(entries)).digest as CKRecordValue

        return record
    }

    private func makeObjectRecord(recordID: CKRecord.ID, kind: VaultKind) -> CKRecord? {
        guard
            let entry = entryIndex[recordID.recordName],
            let vaultPaths = pathsByKind[kind]
        else { return nil }

        let fileURL = entry.url(in: vaultPaths)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            // Deleted between enumeration and upload. Drop it rather than fail
            // the batch; the next backup reconciles.
            log.notice("Skipping vanished archive entry")
            return nil
        }

        var hashed = entry
        if hashed.sha256 == nil {
            do {
                hashed = hashed.withSHA256(try CiphertextDigest.hex(ofFileAt: fileURL))
                entryIndex[recordID.recordName] = hashed
            } catch {
                recordBuildError = error
                return nil
            }
        }

        let record = CKRecord(recordType: CloudBackupSchema.RecordType.object, recordID: recordID)
        record[CloudBackupSchema.ObjectField.role] = hashed.role.rawValue as CKRecordValue
        record[CloudBackupSchema.ObjectField.byteSize] = hashed.byteSize as CKRecordValue
        record[CloudBackupSchema.ObjectField.ciphertextSHA256] = (hashed.sha256 ?? "") as CKRecordValue

        let partCount = CloudBackupSchema.partCount(forByteSize: hashed.byteSize)
        record[CloudBackupSchema.ObjectField.partCount] = partCount as CKRecordValue

        if partCount == 1 {
            // Small enough to attach directly, so no staging copy is needed.
            record[CloudBackupSchema.ObjectField.payload] = CKAsset(fileURL: fileURL)
        }
        return record
    }

    /// Builds the part records for an oversized object and queues them.
    private func stageParts(for entry: VaultArchiveEntry, engine: CKSyncEngine) async throws {
        guard
            let vaultPaths = pathsByKind[entry.vaultKind],
            CloudBackupSchema.partCount(forByteSize: entry.byteSize) > 1
        else { return }

        let recordName = CloudBackupSchema.objectRecordName(for: entry)
        let directory = try CloudBackupStaging.directory(for: entry.vaultKind)
            .appendingPathComponent(recordName, isDirectory: true)
        stagedPartDirectories.insert(directory)

        let parts = try await BlobPartSplitter.shared.split(
            fileAt: entry.url(in: vaultPaths),
            into: directory
        )
        partURLsByRecordName[recordName] = parts

        engine.state.add(
            pendingRecordZoneChanges: parts.indices.map { index in
                .saveRecord(
                    CloudBackupSchema.partRecordID(
                        objectRecordName: recordName,
                        partIndex: index,
                        kind: entry.vaultKind
                    )
                )
            }
        )
    }

    private var partURLsByRecordName: [String: [URL]] = [:]

    private func makePartRecord(recordID: CKRecord.ID) -> CKRecord? {
        let components = recordID.recordName.split(separator: "#")
        guard
            components.count == 2,
            let index = Int(components[1]),
            let parts = partURLsByRecordName[String(components[0])],
            parts.indices.contains(index)
        else { return nil }

        let record = CKRecord(recordType: CloudBackupSchema.RecordType.objectPart, recordID: recordID)
        record[CloudBackupSchema.PartField.objectRecordName] = String(components[0]) as CKRecordValue
        record[CloudBackupSchema.PartField.partIndex] = index as CKRecordValue
        record[CloudBackupSchema.PartField.payload] = CKAsset(fileURL: parts[index])
        return record
    }

    fileprivate func cleanUpStaging() {
        for directory in stagedPartDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        stagedPartDirectories.removeAll()
        partURLsByRecordName.removeAll()
    }
}

// MARK: - CKSyncEngineDelegate

extension CloudBackupService: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            CloudBackupStateStore.save(update.stateSerialization)

        case .accountChange(let change):
            // A different iCloud account must never inherit the previous
            // account's upload queue.
            switch change.changeType {
            case .signOut, .switchAccounts:
                entryIndex.removeAll()
                cleanUpStaging()
                CloudBackupStateStore.clear()
            default:
                break
            }

        case .sentRecordZoneChanges(let sent):
            await handleSent(sent, syncEngine: syncEngine)

        case .didSendChanges:
            cleanUpStaging()

        default:
            break
        }
    }

    private func handleSent(
        _ sent: CKSyncEngine.Event.SentRecordZoneChanges,
        syncEngine: CKSyncEngine
    ) async {
        // An oversized object's own record lands first; its parts follow.
        for record in sent.savedRecords {
            if record.recordID.recordName.contains("#") {
                await recordPartProgress(record)
                continue
            }
            guard let entry = entryIndex[record.recordID.recordName] else { continue }
            if CloudBackupSchema.partCount(forByteSize: entry.byteSize) > 1 {
                try? await stageParts(for: entry, engine: syncEngine)
                await status?.recordProgress(
                    files: entry.role == .blob ? 1 : 0,
                    bytes: 0
                )
            } else {
                await status?.recordProgress(
                    files: entry.role == .blob ? 1 : 0,
                    bytes: entry.byteSize
                )
            }
        }

        for failure in sent.failedRecordSaves {
            let recordID = failure.record.recordID
            switch failure.error.code {
            case .serverRecordChanged:
                // Someone else's copy won. Take theirs and move on.
                continue
            case .zoneNotFound:
                syncEngine.state.add(
                    pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: recordID.zoneID))]
                )
                syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
            case .quotaExceeded:
                // The engine drops a failed change instead of requeuing it, so
                // put it back or the file is silently never uploaded.
                syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
                log.error("iCloud quota exceeded during backup")
            case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited:
                syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
            default:
                log.error("Unrecoverable save failure: \(failure.error.code.rawValue)")
            }
        }
    }

    private func recordPartProgress(_ record: CKRecord) async {
        guard
            let asset = record[CloudBackupSchema.PartField.payload] as? CKAsset,
            let url = asset.fileURL
        else { return }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        await status?.recordProgress(files: 0, bytes: size)
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter(context.options.scope.contains)
        guard !changes.isEmpty else { return nil }
        let batch = Array(changes.prefix(Self.maximumRecordsPerBatch))

        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: batch) { recordID in
            await self.record(for: recordID)
        }
    }

    private func record(for recordID: CKRecord.ID) -> CKRecord? {
        recordID.recordName.contains("#")
            ? makePartRecord(recordID: recordID)
            : makeRecord(for: recordID)
    }
}
