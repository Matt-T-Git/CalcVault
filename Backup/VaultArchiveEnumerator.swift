import Foundation

/// Walks a vault's directory to produce the list of encrypted files to move.
///
/// This deliberately reads the filesystem rather than the decrypted manifest.
/// Two reasons: it needs no vault master key, so the decoy vault can be
/// enumerated without its code, and it surfaces orphaned blobs that
/// `VaultStore` can leave behind after an interrupted import — there is no
/// reconciler elsewhere in the app.
actor VaultArchiveEnumerator {
    static let shared = VaultArchiveEnumerator()

    /// Staging suffix used by `VaultStore.importFile`. Never part of an archive.
    private static let partialSuffix = ".partial"

    /// Lists one vault's files.
    ///
    /// - Parameter computeDigests: hashing a large vault is slow, so callers
    ///   that only need sizes for a progress estimate can skip it and fill the
    ///   digests in later.
    func entries(
        for paths: VaultPaths,
        computeDigests: Bool = true
    ) throws -> [VaultArchiveEntry] {
        var results: [VaultArchiveEntry] = []

        for role in [VaultArchiveRole.keySalt, .keyWrap, .manifest] {
            let url = url(for: role, in: paths)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            try results.append(
                makeEntry(
                    at: url,
                    kind: paths.kind,
                    role: role,
                    fileID: nil,
                    computeDigests: computeDigests
                )
            )
        }

        try results.append(
            contentsOf: itemEntries(
                in: paths.blobs,
                kind: paths.kind,
                role: .blob,
                computeDigests: computeDigests
            )
        )
        try results.append(
            contentsOf: itemEntries(
                in: paths.thumbs,
                kind: paths.kind,
                role: .thumb,
                computeDigests: computeDigests
            )
        )

        return results.sorted()
    }

    /// Builds a combined manifest across several vaults, primary and decoy.
    func manifest(
        for allPaths: [VaultPaths],
        computeDigests: Bool = true
    ) throws -> VaultArchiveManifest {
        var combined: [VaultArchiveEntry] = []
        for paths in allPaths {
            try combined.append(
                contentsOf: entries(for: paths, computeDigests: computeDigests)
            )
        }
        return VaultArchiveManifest(entries: combined)
    }

    /// Re-reads what actually landed on disk so a receiver can compare it
    /// against what the sender promised.
    func verify(
        expected: VaultArchiveManifest,
        pathsByKind: [VaultKind: VaultPaths]
    ) throws -> [VaultArchiveEntry] {
        var observed: [VaultArchiveEntry] = []
        for kind in expected.vaultKinds {
            guard let paths = pathsByKind[kind] else { continue }
            try observed.append(contentsOf: entries(for: paths, computeDigests: true))
        }
        return expected.discrepancies(against: VaultArchiveManifest(entries: observed))
    }

    // MARK: - Private

    private func url(for role: VaultArchiveRole, in paths: VaultPaths) -> URL {
        switch role {
        case .keySalt: paths.saltFile
        case .keyWrap: paths.wrapFile
        case .manifest: paths.manifestFile
        case .blob: paths.blobs
        case .thumb: paths.thumbs
        }
    }

    private func itemEntries(
        in directory: URL,
        kind: VaultKind,
        role: VaultArchiveRole,
        computeDigests: Bool
    ) throws -> [VaultArchiveEntry] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return [] }

        let contents = try fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        )

        var results: [VaultArchiveEntry] = []
        for url in contents {
            try Task.checkCancellation()
            let name = url.lastPathComponent
            // Interrupted imports leave staging files behind; they are not vault data.
            guard !name.hasSuffix(Self.partialSuffix) else { continue }
            // Blob and thumb filenames are item UUIDs. Anything else is foreign.
            guard let fileID = UUID(uuidString: name) else { continue }
            guard
                try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { continue }

            try results.append(
                makeEntry(
                    at: url,
                    kind: kind,
                    role: role,
                    fileID: fileID,
                    computeDigests: computeDigests
                )
            )
        }
        return results
    }

    private func makeEntry(
        at url: URL,
        kind: VaultKind,
        role: VaultArchiveRole,
        fileID: UUID?,
        computeDigests: Bool
    ) throws -> VaultArchiveEntry {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        return VaultArchiveEntry(
            vaultKind: kind,
            role: role,
            fileID: fileID,
            byteSize: Int64(size),
            sha256: computeDigests ? try CiphertextDigest.hex(ofFileAt: url) : nil
        )
    }
}
