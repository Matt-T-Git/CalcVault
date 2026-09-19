import Foundation

/// Scratch space for files CloudKit needs on disk, such as split blob parts
/// and the serialized archive manifest.
///
/// Everything written here is already-encrypted vault ciphertext or non-secret
/// bookkeeping, but it is still marked complete-protection and excluded from
/// device backup so it matches the vault's own posture.
enum CloudBackupStaging {
    static var root: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("MemoryStore", isDirectory: true)
            .appendingPathComponent("CloudBackup", isDirectory: true)
    }

    @discardableResult
    static func ensureRoot() throws -> URL {
        let url = root
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            var mutable = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try mutable.setResourceValues(values)
        }
        try fm.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: url.path
        )
        return url
    }

    static func directory(for kind: VaultKind) throws -> URL {
        let url = try ensureRoot().appendingPathComponent(kind.rawValue, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Clears everything staged. Safe at any point: staging holds only copies.
    static func removeAll() {
        try? FileManager.default.removeItem(at: root)
    }
}
