import Foundation
import UniformTypeIdentifiers

/// Owns every plaintext file created for importing, previewing, or sharing.
/// The directory is protected while the device is locked, excluded from backup,
/// and removed whenever the vault locks.
actor VaultTemporaryFiles {
    static let shared = VaultTemporaryFiles()

    nonisolated private static var root: URL {
        let folderName = "CalcPlaintext-\(Bundle.main.bundleIdentifier ?? "Vault")"
        return FileManager.default.temporaryDirectory
            .appendingPathComponent(folderName, isDirectory: true)
    }

    func makeURL(filename: String) throws -> URL {
        try Self.makeURLSync(filename: filename)
    }

    /// Used by synchronous `Transferable` import closures. Files still live under the
    /// actor-owned root, so `removeAll()` clears them on lock and launch.
    nonisolated static func makeURLSync(filename: String) throws -> URL {
        try ensureDirectorySync()
        let safeName = sanitizedFilename(filename)
        let container = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: container,
            withIntermediateDirectories: false,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        return container.appendingPathComponent(safeName, isDirectory: false)
    }

    func copyImportedFile(from sourceURL: URL) throws -> (url: URL, filename: String, contentType: UTType) {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let values = try sourceURL.resourceValues(forKeys: [
            .isRegularFileKey, .nameKey, .contentTypeKey
        ])
        guard values.isRegularFile == true else {
            throw SecurityError.unsupportedFile
        }

        let filename = values.name ?? sourceURL.lastPathComponent
        let contentType = values.contentType
            ?? UTType(filenameExtension: sourceURL.pathExtension)
            ?? .data
        let destination = try makeURL(filename: filename)

        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(
            readingItemAt: sourceURL,
            options: [],
            error: &coordinationError
        ) { coordinatedURL in
            do {
                try FileManager.default.copyItem(at: coordinatedURL, to: destination)
                try FileManager.default.setAttributes(
                    [.protectionKey: FileProtectionType.complete],
                    ofItemAtPath: destination.path
                )
            } catch {
                copyError = error
            }
        }

        if let error = coordinationError {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        if let error = copyError {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        return (destination, filename, contentType)
    }

    func remove(_ url: URL?) {
        guard let url else { return }
        let container = url.deletingLastPathComponent()
        guard container.deletingLastPathComponent() == Self.root else { return }
        try? FileManager.default.removeItem(at: container)
    }

    func removeAll(keeping fileURLs: Set<URL> = []) {
        let manager = FileManager.default
        guard !fileURLs.isEmpty else {
            try? manager.removeItem(at: Self.root)
            return
        }
        let keep = Set(fileURLs.map { $0.deletingLastPathComponent().standardizedFileURL })
        guard let contents = try? manager.contentsOfDirectory(
            at: Self.root,
            includingPropertiesForKeys: nil
        ) else { return }
        for url in contents where !keep.contains(url.standardizedFileURL) {
            try? manager.removeItem(at: url)
        }
    }

    nonisolated private static func ensureDirectorySync() throws {
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var directory = root
        try directory.setResourceValues(values)
    }

    nonisolated private static func sanitizedFilename(_ filename: String) -> String {
        let candidate = (filename as NSString).lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return candidate.isEmpty ? "File" : candidate
    }
}
