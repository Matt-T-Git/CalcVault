import Foundation

enum VaultKind: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case primary
    case decoy

    var id: String { rawValue }
}

struct VaultPaths: Sendable {
    private static let folderName = "MemoryStore"
    let kind: VaultKind
    private let baseURL: URL

    init(kind: VaultKind = .primary, baseURL: URL? = nil) {
        self.kind = kind
        self.baseURL = baseURL ?? Self.baseRoot
    }

    /// Existing installs keep the primary vault directly in MemoryStore.
    private static var baseRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent(folderName, isDirectory: true)
    }

    var root: URL {
        switch kind {
        case .primary:
            baseURL
        case .decoy:
            baseURL.appendingPathComponent("Decoy", isDirectory: true)
        }
    }

    var blobs: URL { root.appendingPathComponent("blobs", isDirectory: true) }
    var thumbs: URL { root.appendingPathComponent("thumbs", isDirectory: true) }
    var wrapFile: URL { root.appendingPathComponent("wrap.dat") }
    var saltFile: URL { root.appendingPathComponent("salt.dat") }
    var manifestFile: URL { root.appendingPathComponent("manifest.enc") }
    var configFile: URL { root.appendingPathComponent("config.plist") }

    func blobURL(for id: UUID) -> URL {
        blobs.appendingPathComponent(id.uuidString)
    }

    func thumbURL(for id: UUID) -> URL {
        thumbs.appendingPathComponent(id.uuidString)
    }

    func ensureDirectories() throws {
        let fm = FileManager.default
        for url in [root, blobs, thumbs] {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutable = url
            try mutable.setResourceValues(values)
        }
        try Self.applyCompleteProtection(to: root)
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
