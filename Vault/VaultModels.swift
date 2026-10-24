import Foundation
import UniformTypeIdentifiers

enum VaultMediaType: String, Codable, Sendable {
    case image
    case video
    case audio
    case file
    /// A password record. Shown only in the Passwords list, never in the media grid.
    case password

    /// Photos Library save/restore is image and video only — audio stays a file share.
    var supportsPhotos: Bool {
        switch self {
        case .image, .video: true
        case .audio, .file, .password: false
        }
    }

    /// Grid thumbnails for photos, videos, and documents can be blurred. Audio stays an icon.
    var supportsThumbnailBlur: Bool {
        switch self {
        case .image, .video, .file: true
        case .audio, .password: false
        }
    }
}

enum VaultPasswordFormat {
    static let utiIdentifier = "com.filesafe.calc.password"
}

struct VaultFolder: Identifiable, Codable, Sendable, Hashable {
    let id: UUID
    var name: String
    /// `nil` = root folder. Non-nil must point at a root folder (one level of nesting only).
    var parentID: UUID?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        parentID: UUID? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.createdAt = createdAt
    }

    var isRoot: Bool { parentID == nil }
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
    var isFavorite: Bool
    /// Hidden items remain available inside their assigned folder but are excluded from
    /// the All and Favourites filters.
    var isHiddenFromLibrary: Bool
    /// Grid-only. The stored thumbnail and the opened item stay unchanged.
    var isThumbnailBlurred: Bool
    /// `nil` = unfiled (visible under All).
    var folderID: UUID?
    /// Playback length for videos, in seconds. `nil` for non-videos and older vault entries
    /// that have not been backfilled yet.
    var durationSeconds: Double?

    init(
        id: UUID = UUID(),
        displayName: String,
        mediaType: VaultMediaType,
        byteSize: Int64,
        createdAt: Date = Date(),
        uti: String,
        isLarge: Bool,
        sourceLocalIdentifier: String? = nil,
        isFavorite: Bool = false,
        isHiddenFromLibrary: Bool = false,
        isThumbnailBlurred: Bool = false,
        folderID: UUID? = nil,
        durationSeconds: Double? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.mediaType = mediaType
        self.byteSize = byteSize
        self.createdAt = createdAt
        self.uti = uti
        self.isLarge = isLarge
        self.sourceLocalIdentifier = sourceLocalIdentifier
        self.isFavorite = isFavorite
        self.isHiddenFromLibrary = isHiddenFromLibrary
        self.isThumbnailBlurred = isThumbnailBlurred
        self.folderID = folderID
        self.durationSeconds = durationSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case id, displayName, mediaType, byteSize, createdAt, uti, isLarge
        case sourceLocalIdentifier, isFavorite, isHiddenFromLibrary, isThumbnailBlurred, folderID
        case durationSeconds
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        displayName = try values.decode(String.self, forKey: .displayName)
        mediaType = try values.decode(VaultMediaType.self, forKey: .mediaType)
        byteSize = try values.decode(Int64.self, forKey: .byteSize)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        uti = try values.decode(String.self, forKey: .uti)
        isLarge = try values.decode(Bool.self, forKey: .isLarge)
        sourceLocalIdentifier = try values.decodeIfPresent(String.self, forKey: .sourceLocalIdentifier)
        isFavorite = try values.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        isHiddenFromLibrary = try values.decodeIfPresent(Bool.self, forKey: .isHiddenFromLibrary) ?? false
        isThumbnailBlurred = try values.decodeIfPresent(Bool.self, forKey: .isThumbnailBlurred) ?? false
        folderID = try values.decodeIfPresent(UUID.self, forKey: .folderID)
        durationSeconds = try values.decodeIfPresent(Double.self, forKey: .durationSeconds)
    }
}

struct VaultManifest: Codable, Sendable {
    var items: [VaultItem]
    var folders: [VaultFolder]

    init(items: [VaultItem] = [], folders: [VaultFolder] = []) {
        self.items = items
        self.folders = folders
    }

    private enum CodingKeys: String, CodingKey {
        case items, folders
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        items = try values.decode([VaultItem].self, forKey: .items)
        folders = try values.decodeIfPresent([VaultFolder].self, forKey: .folders) ?? []
    }

    /// Older Files imports stored audio as `.file`. Promote those so they appear under Audio.
    @discardableResult
    mutating func migrateLegacyAudioItems() -> Bool {
        var changed = false
        for index in items.indices {
            guard items[index].mediaType == .file else { continue }
            guard let type = UTType(items[index].uti), type.vaultMediaType == .audio else { continue }
            items[index].mediaType = .audio
            changed = true
        }
        return changed
    }
}

extension UTType {
    var vaultMediaType: VaultMediaType {
        // Movies can also carry an audio track; keep them as video.
        if conforms(to: .movie) || conforms(to: .video) { return .video }
        if conforms(to: .image) { return .image }
        if conforms(to: .audio) || conforms(to: .mpeg4Audio) { return .audio }
        if identifier == VaultPasswordFormat.utiIdentifier { return .password }
        return .file
    }
}
