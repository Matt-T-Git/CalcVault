import Foundation

/// Receives both vaults from the sending iPhone.
///
/// Everything lands in a staging directory first. The real vault locations
/// are only written once the full manifest has been verified, so an
/// interrupted transfer leaves this iPhone exactly as it was rather than
/// half-populated and appearing usable.
actor TransferReceiver {
    private let transport: any PeerTransport
    private let pathsByKind: [VaultKind: VaultPaths]
    private let status: CloudBackupStatus?

    private var expected: VaultArchiveManifest?
    private var keyMaterial: [VaultKind: TransferMessage.VaultKeyMaterial] = [:]
    private var staging: URL?

    init(
        transport: any PeerTransport,
        pathsByKind: [VaultKind: VaultPaths],
        status: CloudBackupStatus?
    ) {
        self.transport = transport
        self.pathsByKind = pathsByKind
        self.status = status
    }

    /// - Returns: whether the source device had biometric unlock enabled, so
    ///   the UI can offer to set it up again here.
    @discardableResult
    func receive() async throws -> Bool {
        let staging = try makeStagingDirectory()
        self.staging = staging
        defer { try? FileManager.default.removeItem(at: staging) }

        var currentEntry: VaultArchiveEntry?
        var currentHandle: FileHandle?

        func closeCurrent() {
            try? currentHandle?.close()
            currentHandle = nil
            currentEntry = nil
        }
        defer { closeCurrent() }

        while true {
            try Task.checkCancellation()
            let message = try TransferMessage.decoded(from: try await transport.receiveFrame())

            switch message {
            case .start(let start):
                try handleStart(start)
                try await write(.acknowledge(.init(stage: .ready, entryID: nil)))

            case .vaultKeyMaterial(let material):
                keyMaterial[material.vaultKind] = material

            case .fileStart(let fileStart):
                closeCurrent()
                currentEntry = fileStart.entry
                currentHandle = try makeFile(
                    for: fileStart.entry,
                    in: staging
                )

            case .fileChunk(let data):
                guard let handle = currentHandle else {
                    throw SecurityError.transferFailed(
                        String(localized: "Received file data out of order.")
                    )
                }
                try handle.write(contentsOf: data)
                await status?.recordProgress(files: 0, bytes: Int64(data.count))

            case .fileComplete(let complete):
                guard let entry = currentEntry, entry.id == complete.entryID else {
                    throw SecurityError.transferFailed(
                        String(localized: "Received file data out of order.")
                    )
                }
                try currentHandle?.synchronize()
                closeCurrent()
                await status?.recordProgress(
                    files: entry.role == .blob ? 1 : 0,
                    bytes: 0
                )

            case .transferComplete(let complete):
                closeCurrent()
                try await finish(complete, staging: staging)
                return keyMaterial[.primary]?.biometricsWereEnabled ?? false

            case .cancel(let cancel):
                throw SecurityError.transferFailed(cancel.reason)

            case .acknowledge:
                continue
            }
        }
    }

    // MARK: - Steps

    private func handleStart(_ start: TransferMessage.Start) throws {
        guard start.protocolVersion == TransferMessage.protocolVersion else {
            throw SecurityError.incompatibleTransferVersion
        }
        // Refuse to overwrite a vault that already holds something.
        for kind in start.vaultKinds {
            guard let paths = pathsByKind[kind] else { continue }
            if VaultConfig.load(from: paths).isSetup {
                throw SecurityError.destinationVaultNotEmpty
            }
        }
        guard hasRoomFor(start.manifest.totalByteSize) else {
            throw SecurityError.insufficientStorage
        }

        expected = start.manifest
        if let status {
            let files = start.manifest.fileCount
            let bytes = start.manifest.totalByteSize
            Task { @MainActor in
                status.reset(filesTotal: files, bytesTotal: bytes)
                status.phase = .transferring
            }
        }
    }

    private func finish(
        _ complete: TransferMessage.TransferComplete,
        staging: URL
    ) async throws {
        guard let expected else { throw SecurityError.archiveIncomplete }
        await setPhase(.verifying)

        guard expected.digest == complete.manifestDigest else {
            throw SecurityError.archiveIncomplete
        }

        // Re-hash what actually landed rather than trusting the sender.
        var observed: [VaultArchiveEntry] = []
        for entry in expected.entries {
            let url = stagedURL(for: entry, in: staging)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw SecurityError.archiveIncomplete
            }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            observed.append(
                VaultArchiveEntry(
                    vaultKind: entry.vaultKind,
                    role: entry.role,
                    fileID: entry.fileID,
                    byteSize: Int64(size),
                    sha256: try CiphertextDigest.hex(ofFileAt: url)
                )
            )
        }

        let problems = expected.discrepancies(against: VaultArchiveManifest(entries: observed))
        guard problems.isEmpty else { throw SecurityError.archiveIncomplete }

        // Only now is it safe to touch the real vault.
        try install(from: staging)
        await setPhase(.finished)
        try await write(.acknowledge(.init(stage: .verified, entryID: nil)))
    }

    private func install(from staging: URL) throws {
        guard let expected else { return }

        for kind in Set(expected.entries.map(\.vaultKind)) {
            guard let paths = pathsByKind[kind] else { continue }
            try paths.ensureDirectories()
        }

        for entry in expected.entries {
            guard let paths = pathsByKind[entry.vaultKind] else { continue }
            try move(
                from: stagedURL(for: entry, in: staging),
                to: entry.url(in: paths)
            )
        }

        // Key material last: until wrap.dat exists the vault reads as not set
        // up, so a crash before this point leaves nothing half-usable.
        for (kind, material) in keyMaterial {
            guard let paths = pathsByKind[kind] else { continue }
            try VaultPaths.writeProtected(material.saltData, to: paths.saltFile)
            try VaultPaths.writeProtected(material.wrapData, to: paths.wrapFile)

            var config = VaultConfig.load(from: paths)
            config.isSetup = true
            // Biometrics are bound to the source device and cannot travel.
            config.biometricsEnabled = false
            config.failedAttempts = 0
            config.lockoutUntil = nil
            if kind == .primary {
                config.decoyModeEnabled = keyMaterial[.decoy] != nil
            }
            try config.save(to: paths)
        }
    }

    // MARK: - Files

    private func makeStagingDirectory() throws -> URL {
        let url = try CloudBackupStaging.ensureRoot()
            .appendingPathComponent("incoming-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func stagedURL(for entry: VaultArchiveEntry, in staging: URL) -> URL {
        staging.appendingPathComponent(
            entry.id.replacingOccurrences(of: "/", with: "_")
        )
    }

    private func makeFile(for entry: VaultArchiveEntry, in staging: URL) throws -> FileHandle {
        let url = stagedURL(for: entry, in: staging)
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        guard fm.createFile(
            atPath: url.path,
            contents: nil,
            attributes: [.protectionKey: FileProtectionType.complete]
        ) else {
            throw SecurityError.transferFailed(
                String(localized: "Couldn’t save the incoming file.")
            )
        }
        return try FileHandle(forWritingTo: url)
    }

    private func move(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try fm.moveItem(at: source, to: destination)
        try fm.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: destination.path
        )
    }

    private func hasRoomFor(_ byteSize: Int64) -> Bool {
        guard let values = try? CloudBackupStaging.root.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        ), let available = values.volumeAvailableCapacityForImportantUsage else {
            return true
        }
        // Staging plus the installed copy briefly coexist, so require headroom.
        return available > byteSize + (byteSize / 10)
    }

    // MARK: - Plumbing

    private func write(_ message: TransferMessage) async throws {
        try await transport.send(frame: message.encoded())
    }

    private func setPhase(_ phase: CloudBackupStatus.Phase) async {
        guard let status else { return }
        await MainActor.run { status.phase = phase }
    }
}
