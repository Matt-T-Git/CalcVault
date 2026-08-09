import Foundation

enum VaultPaths {
    private static let folderName = "MemoryStore"

    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent(folderName, isDirectory: true)
    }

    static var blobs: URL { root.appendingPathComponent("blobs", isDirectory: true) }
    static var thumbs: URL { root.appendingPathComponent("thumbs", isDirectory: true) }
    static var wrapFile: URL { root.appendingPathComponent("wrap.dat") }
    static var saltFile: URL { root.appendingPathComponent("salt.dat") }
    static var manifestFile: URL { root.appendingPathComponent("manifest.enc") }
    static var configFile: URL { root.appendingPathComponent("config.plist") }

    static func blobURL(for id: UUID) -> URL {
        blobs.appendingPathComponent(id.uuidString)
    }

    static func thumbURL(for id: UUID) -> URL {
        thumbs.appendingPathComponent(id.uuidString)
    }

    static func ensureDirectories() throws {
        let fm = FileManager.default
        for url in [root, blobs, thumbs] {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutable = url
            try mutable.setResourceValues(values)
        }
        try applyCompleteProtection(to: root)
    }

    static func applyCompleteProtection(to directory: URL) throws {
        let fm = FileManager.default
        try fm.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: directory.path
        )

        guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: nil) else { return }
        for case let fileURL as URL in enumerator {
            try? fm.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: fileURL.path
            )
        }
    }

    static func writeProtected(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}
