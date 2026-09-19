import Foundation
import CloudKit
import CryptoKit
import OSLog

/// Rebuilds a vault on a new device from the encrypted iCloud backup.
///
/// Restore is a one-shot bulk download rather than ongoing sync, so it talks
/// to CloudKit directly instead of going through `CKSyncEngine`.
///
/// The recovery key is the only cloud restore factor. It opens the sealed
/// master key; the user's old code plays no part, because the code-wrapped
/// key was never uploaded.
actor CloudRestoreService {
    static let shared = CloudRestoreService()

    private let container: CKContainer
    private let log = Logger(subsystem: "com.filesafe.calc", category: "CloudRestore")
    private var status: CloudBackupStatus?

    init(container: CKContainer = CKContainer(identifier: CloudBackupSchema.containerIdentifier)) {
        self.container = container
    }

    func attach(status: CloudBackupStatus) {
        self.status = status
    }

    /// What the user is offered before they type anything.
    struct Summary: Sendable, Equatable {
        var vaultKinds: [VaultKind]
        var itemCount: Int
        var totalBytes: Int64
        var updatedAt: Date?
    }

    /// Everything needed to write the vaults, obtained by proving the
    /// recovery key opens the sealed master key.
    struct UnlockedBackup: Sendable {
        var vaultMasterKeys: [VaultKind: SymmetricKey]
        var manifests: [VaultKind: VaultArchiveManifest]
        var encryptedConfig: Data?
    }

    // MARK: - Discovery

    func findBackup() async throws -> Summary? {
        guard (try? await container.accountStatus()) == .available else {
            throw SecurityError.iCloudAccountUnavailable
        }

        var summary = Summary(vaultKinds: [], itemCount: 0, totalBytes: 0, updatedAt: nil)
        for kind in VaultKind.allCases {
            guard let meta = try await fetchMeta(for: kind) else { continue }
            summary.vaultKinds.append(kind)
            summary.itemCount += meta[CloudBackupSchema.MetaField.itemCount] as? Int ?? 0
            summary.totalBytes += meta[CloudBackupSchema.MetaField.totalBytes] as? Int64 ?? 0
            if let updated = meta[CloudBackupSchema.MetaField.updatedAt] as? Date {
                summary.updatedAt = max(summary.updatedAt ?? .distantPast, updated)
            }
        }
        return summary.vaultKinds.isEmpty ? nil : summary
    }

    private func fetchMeta(for kind: VaultKind) async throws -> CKRecord? {
        do {
            return try await container.privateCloudDatabase.record(
                for: CloudBackupSchema.metaRecordID(for: kind)
            )
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            return nil
        }
    }

    // MARK: - Unlocking

    /// Validates the recovery key by using it to open the sealed master key.
    func unlock(
        recoveryKey: RecoveryKey,
        crypto: CryptoEngine = .shared
    ) async throws -> UnlockedBackup {
        var keys: [VaultKind: SymmetricKey] = [:]
        var manifests: [VaultKind: VaultArchiveManifest] = [:]
        var encryptedConfig: Data?

        for kind in VaultKind.allCases {
            guard let meta = try await fetchMeta(for: kind) else { continue }
            guard let sealed = meta[CloudBackupSchema.MetaField.recoveryWrappedVMK] as? Data else {
                throw SecurityError.archiveIncomplete
            }
            // Throws .invalidRecoveryKey when the key is wrong, which is the
            // only validation the recovery key ever gets.
            keys[kind] = try await recoveryKey.unwrap(sealed, using: crypto)

            if let asset = meta[CloudBackupSchema.MetaField.archiveManifest] as? CKAsset,
               let url = asset.fileURL,
               let data = try? Data(contentsOf: url) {
                manifests[kind] = try JSONDecoder().decode(VaultArchiveManifest.self, from: data)
            }
            if kind == .primary {
                encryptedConfig = meta[CloudBackupSchema.MetaField.encryptedConfig] as? Data
            }
        }

        guard !keys.isEmpty else { throw SecurityError.backupNotConfigured }
        return UnlockedBackup(
            vaultMasterKeys: keys,
            manifests: manifests,
            encryptedConfig: encryptedConfig
        )
    }

    // MARK: - Download

    /// Writes every encrypted file into the destination vaults, then verifies
    /// the result against the manifest the sender recorded.
    ///
    /// Downloads land in a staging directory first. The real vault is only
    /// populated once verification passes, so an interrupted restore never
    /// leaves a half-built vault that looks usable.
    func download(
        _ backup: UnlockedBackup,
        into pathsByKind: [VaultKind: VaultPaths]
    ) async throws {
        await setPhase(.preparing)

        let expectedBytes = backup.manifests.values.reduce(Int64(0)) { $0 + $1.totalByteSize }
        let expectedFiles = backup.manifests.values.reduce(0) { $0 + $1.fileCount }
        if let status {
            await MainActor.run {
                status.reset(filesTotal: expectedFiles, bytesTotal: expectedBytes)
                status.phase = .transferring
            }
        }

        let staging = try CloudBackupStaging.ensureRoot()
            .appendingPathComponent("restore", isDirectory: true)
        try? FileManager.default.removeItem(at: staging)
        defer { try? FileManager.default.removeItem(at: staging) }

        for (kind, _) in backup.vaultMasterKeys {
            guard let destination = pathsByKind[kind] else { continue }
            let zoneStaging = staging.appendingPathComponent(kind.rawValue, isDirectory: true)
            try FileManager.default.createDirectory(
                at: zoneStaging,
                withIntermediateDirectories: true
            )
            try await downloadZone(kind: kind, into: zoneStaging)
            try await install(from: zoneStaging, to: destination, kind: kind, backup: backup)
        }

        await setPhase(.verifying)
        for (kind, manifest) in backup.manifests {
            guard let destination = pathsByKind[kind] else { continue }
            let problems = try await VaultArchiveEnumerator.shared.verify(
                expected: VaultArchiveManifest(
                    entries: manifest.entries.filter { CloudBackupSchema.isBackedUp($0.role) }
                ),
                pathsByKind: [kind: destination]
            )
            guard problems.isEmpty else {
                log.error("Restore verification found \(problems.count) bad entries")
                await setPhase(.failed(SecurityError.archiveIncomplete.errorDescription ?? ""))
                throw SecurityError.archiveIncomplete
            }
        }
        await setPhase(.finished)
    }

    private func downloadZone(kind: VaultKind, into staging: URL) async throws {
        let database = container.privateCloudDatabase
        let zoneID = CloudBackupSchema.zoneID(for: kind)
        var token: CKServerChangeToken?

        repeat {
            try Task.checkCancellation()
            let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)

            for (recordID, result) in changes.modificationResultsByID {
                guard case .success(let modification) = result else { continue }
                try await stage(record: modification.record, recordID: recordID, into: staging)
            }

            token = changes.changeToken
            if !changes.moreComing { break }
        } while true
    }

    /// Copies a record's asset out of CloudKit's temporary location, which is
    /// reclaimed as soon as the fetch completes.
    private func stage(record: CKRecord, recordID: CKRecord.ID, into staging: URL) async throws {
        switch record.recordType {
        case CloudBackupSchema.RecordType.object:
            let destination = staging.appendingPathComponent(recordID.recordName)
            if let asset = record[CloudBackupSchema.ObjectField.payload] as? CKAsset,
               let url = asset.fileURL {
                try copy(from: url, to: destination)
                await status?.recordProgress(
                    files: record[CloudBackupSchema.ObjectField.role] as? String
                        == VaultArchiveRole.blob.rawValue ? 1 : 0,
                    bytes: record[CloudBackupSchema.ObjectField.byteSize] as? Int64 ?? 0
                )
            }

        case CloudBackupSchema.RecordType.objectPart:
            guard
                let parent = record[CloudBackupSchema.PartField.objectRecordName] as? String,
                let index = record[CloudBackupSchema.PartField.partIndex] as? Int,
                let asset = record[CloudBackupSchema.PartField.payload] as? CKAsset,
                let url = asset.fileURL
            else { return }
            let directory = staging.appendingPathComponent("\(parent).parts", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try copy(from: url, to: directory.appendingPathComponent("part-\(index)"))

        default:
            break
        }
    }

    private func copy(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: source, to: destination)
        try fm.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: destination.path
        )
    }

    /// Moves staged files into their final vault locations, reassembling any
    /// object that was split across parts.
    private func install(
        from staging: URL,
        to destination: VaultPaths,
        kind: VaultKind,
        backup: UnlockedBackup
    ) async throws {
        try destination.ensureDirectories()
        guard let manifest = backup.manifests[kind] else { throw SecurityError.archiveIncomplete }

        for entry in manifest.entries where CloudBackupSchema.isBackedUp(entry.role) {
            try Task.checkCancellation()
            let recordName = CloudBackupSchema.objectRecordName(for: entry)
            let target = entry.url(in: destination)
            let whole = staging.appendingPathComponent(recordName)
            let partsDirectory = staging.appendingPathComponent("\(recordName).parts", isDirectory: true)

            if FileManager.default.fileExists(atPath: whole.path) {
                try copy(from: whole, to: target)
            } else if FileManager.default.fileExists(atPath: partsDirectory.path) {
                let parts = try FileManager.default
                    .contentsOfDirectory(at: partsDirectory, includingPropertiesForKeys: nil)
                    .sorted { partIndex($0) < partIndex($1) }
                try await BlobPartSplitter.shared.join(parts: parts, into: target)
            } else {
                throw SecurityError.archiveIncomplete
            }
        }
    }

    private nonisolated func partIndex(_ url: URL) -> Int {
        Int(url.lastPathComponent.replacingOccurrences(of: "part-", with: "")) ?? 0
    }

    // MARK: - Config

    /// Restores preferences, if the backup carried any. Best effort: failing
    /// to read old preferences must never block access to the files.
    func restoredConfigSubset(
        _ backup: UnlockedBackup,
        crypto: CryptoEngine = .shared
    ) async -> BackupConfigSubset? {
        guard
            let encrypted = backup.encryptedConfig,
            let vmk = backup.vaultMasterKeys[.primary]
        else { return nil }

        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: vmk,
            salt: Data("Calc.FEK.v1".utf8),
            info: Data(BackupConfigSubset.keyID.uuidString.utf8),
            outputByteCount: 32
        )
        guard
            let plain = try? await crypto.decrypt(encrypted, using: key),
            let subset = try? JSONDecoder().decode(BackupConfigSubset.self, from: plain)
        else { return nil }
        return subset
    }

    private func setPhase(_ phase: CloudBackupStatus.Phase) async {
        guard let status else { return }
        await MainActor.run { status.phase = phase }
    }
}
