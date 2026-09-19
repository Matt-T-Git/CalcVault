import Foundation
import System

/// Streams both vaults to the receiving iPhone.
///
/// Nothing is decrypted on the way out. Blobs, thumbnails and the manifest go
/// across as the exact ciphertext already on disk, and the master key travels
/// as `wrap.dat` plus `salt.dat` — still sealed under the user's code. A
/// raw key never exists on the wire in any form.
///
/// The source vault is only ever read. Even a successful transfer leaves this
/// iPhone untouched; deleting is the user's decision, made later.
actor TransferSender {
    private let transport: any PeerTransport
    private let pathsByKind: [VaultKind: VaultPaths]
    private let status: CloudBackupStatus?

    /// Small enough that a framed chunk is a couple of TLS records, not a
    /// megabyte-sized `Data` sitting on both devices.
    private let chunkByteSize = 64 * 1024

    init(
        transport: any PeerTransport,
        pathsByKind: [VaultKind: VaultPaths],
        status: CloudBackupStatus?
    ) {
        self.transport = transport
        self.pathsByKind = pathsByKind
        self.status = status
    }

    func send() async throws {
        await publishProgress(
            from: try await VaultArchiveEnumerator.shared.manifest(
                for: Array(pathsByKind.values),
                computeDigests: false
            ),
            phase: .preparing
        )

        let manifest = try await buildManifest()
        let payloadEntries = manifest.entries.filter { !$0.role.isKeyMaterial }
        await publishProgress(from: VaultArchiveManifest(entries: payloadEntries), phase: .transferring)

        try await write(.start(.init(
            protocolVersion: TransferMessage.protocolVersion,
            manifest: VaultArchiveManifest(entries: payloadEntries),
            vaultKinds: Array(pathsByKind.keys).sorted { $0.rawValue < $1.rawValue }
        )))

        // The receiver checks the version before anything else is sent, so a
        // mismatched pair fails fast instead of part-way through 50 GB.
        try await expectAcknowledgement(.ready)

        for kind in pathsByKind.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            try await sendKeyMaterial(for: kind)
        }

        for entry in payloadEntries {
            try Task.checkCancellation()
            try await sendFile(entry)
        }

        try await write(.transferComplete(.init(
            manifestDigest: VaultArchiveManifest(entries: payloadEntries).digest,
            fileCount: payloadEntries.count,
            totalByteSize: payloadEntries.reduce(0) { $0 + $1.byteSize }
        )))

        await setPhase(.verifying)
        try await expectAcknowledgement(.verified)
        await setPhase(.finished)
    }

    // MARK: - Steps

    private func buildManifest() async throws -> VaultArchiveManifest {
        try await VaultArchiveEnumerator.shared.manifest(
            for: Array(pathsByKind.values),
            computeDigests: true
        )
    }

    private func sendKeyMaterial(for kind: VaultKind) async throws {
        guard let paths = pathsByKind[kind] else { return }
        let wrap = try Data(contentsOf: paths.wrapFile)
        let salt = try Data(contentsOf: paths.saltFile)

        try await write(.vaultKeyMaterial(.init(
            vaultKind: kind,
            wrapData: wrap,
            saltData: salt,
            // The keychain item is bound to this device's biometrics and
            // cannot move; the receiver only uses this to offer re-enrolment.
            biometricsWereEnabled: VaultConfig.load(from: paths).biometricsEnabled
        )))
    }

    private func sendFile(_ entry: VaultArchiveEntry) async throws {
        guard let paths = pathsByKind[entry.vaultKind] else { return }
        let url = entry.url(in: paths)

        try await write(.fileStart(.init(entry: entry)))

        // POSIX reads, not `FileHandle`: the Foundation overlay can raise an
        // Objective-C exception on protected files, which Swift cannot catch.
        let fd = try FileChunkReader.open(url)
        defer { try? fd.close() }
        var buffer = [UInt8](repeating: 0, count: chunkByteSize)
        var inFlight = 0

        while true {
            try Task.checkCancellation()
            let count = try FileChunkReader.readChunk(from: fd, into: &buffer)
            if count == 0 { break }
            try await write(.fileChunk(Data(buffer[0..<count])))
            inFlight += count
            await status?.recordProgress(files: 0, bytes: Int64(count))
            if inFlight >= TransferFraming.flowControlWindowByteSize {
                try await expectAcknowledgement(.window)
                inFlight = 0
            }
        }

        try await write(.fileComplete(.init(
            entryID: entry.id,
            sha256: entry.sha256 ?? ""
        )))
        try await expectAcknowledgement(.fileStored)

        await status?.recordProgress(
            files: entry.role == .blob ? 1 : 0,
            bytes: 0
        )
    }

    // MARK: - Plumbing

    private func write(_ message: TransferMessage) async throws {
        try await transport.send(frame: message.encoded())
    }

    private func expectAcknowledgement(_ stage: TransferMessage.Acknowledge.Stage) async throws {
        let frame = try await transport.receiveFrame()
        switch try TransferMessage.decoded(from: frame) {
        case .acknowledge(let ack) where ack.stage == stage:
            return
        case .cancel(let cancel):
            throw SecurityError.transferFailed(cancel.reason)
        default:
            throw SecurityError.transferFailed(
                String(localized: "The other device replied unexpectedly.")
            )
        }
    }

    private func publishProgress(
        from manifest: VaultArchiveManifest,
        phase: CloudBackupStatus.Phase
    ) async {
        guard let status else { return }
        let payload = manifest.entries.filter { !$0.role.isKeyMaterial }
        await MainActor.run {
            status.reset(
                filesTotal: payload.count { $0.role == .blob },
                bytesTotal: payload.reduce(0) { $0 + $1.byteSize }
            )
            status.phase = phase
        }
    }

    private func setPhase(_ phase: CloudBackupStatus.Phase) async {
        guard let status else { return }
        await MainActor.run { status.phase = phase }
    }
}
