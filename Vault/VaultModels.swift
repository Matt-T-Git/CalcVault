import Foundation
import UniformTypeIdentifiers

enum VaultMediaType: String, Codable, Sendable {
    case image
    case video
    case file
}

struct VaultItem: Identifiable, Codable, Sendable, Hashable {
    let id: UUID
    var displayName: String
    var mediaType: VaultMediaType
    var byteSize: Int64
    var createdAt: Date
    var uti: String
    var isLarge: Bool
    /// Ephemeral Photo Library id for post-import deletion only; not persisted long-term after import flow.
    var sourceLocalIdentifier: String?

    init(
        id: UUID = UUID(),
        displayName: String,
        mediaType: VaultMediaType,
        byteSize: Int64,
        createdAt: Date = Date(),
        uti: String,
        isLarge: Bool,
        sourceLocalIdentifier: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.mediaType = mediaType
        self.byteSize = byteSize
        self.createdAt = createdAt
        self.uti = uti
        self.isLarge = isLarge
        self.sourceLocalIdentifier = sourceLocalIdentifier
    }
}

struct VaultManifest: Codable, Sendable {
    var items: [VaultItem]
}

extension UTType {
    var vaultMediaType: VaultMediaType {
        if conforms(to: .movie) || conforms(to: .video) { return .video }
        if conforms(to: .image) { return .image }
        return .file
    }
}
