import Foundation
import UIKit
import UniformTypeIdentifiers
import ImageIO
import AVFoundation

actor VaultStore {
    static let shared = VaultStore()

    private let session = VaultCryptoSession.shared
    private let largeThreshold: Int64 = 8 * 1024 * 1024 // 8 MB → chunked path

    func listItems() async throws -> [VaultItem] {
        let manifest = try await session.loadManifest()
        return manifest.items.sorted { $0.createdAt > $1.createdAt }
    }

    func importFile(
        from sourceURL: URL,
        displayName: String,
        uti: UTType,
        sourceLocalIdentifier: String?
    ) async throws -> VaultItem {
        try Task.checkCancellation()

        let values = try sourceURL.resourceValues(forKeys: [.fileSizeKey])
        let size = Int64(values.fileSize ?? 0)
        let isLarge = size >= largeThreshold || uti.vaultMediaType == .video
        let id = UUID()

        try await session.encryptFile(from: sourceURL, fileID: id, large: isLarge)

        if let thumb = await makeThumbnail(from: sourceURL, type: uti.vaultMediaType) {
            let encryptedThumb = try await session.encryptPayload(thumb, fileID: id)
            try VaultPaths.writeProtected(encryptedThumb, to: VaultPaths.thumbURL(for: id))
        }

        let item = VaultItem(
            id: id,
            displayName: displayName,
            mediaType: uti.vaultMediaType,
            byteSize: size,
            uti: uti.identifier,
            isLarge: isLarge,
            sourceLocalIdentifier: sourceLocalIdentifier
        )

        var manifest = try await session.loadManifest()
        // Strip any lingering source ids from older items for hygiene
        manifest.items = manifest.items.map { old in
            var copy = old
            copy.sourceLocalIdentifier = nil
            return copy
        }
        manifest.items.append(item)
        try await session.persistManifest(manifest)
        return item
    }

    func clearSourceIdentifiers() async throws {
        var manifest = try await session.loadManifest()
        for i in manifest.items.indices {
            manifest.items[i].sourceLocalIdentifier = nil
        }
        try await session.persistManifest(manifest)
    }

    func deleteItem(_ id: UUID) async throws {
        var manifest = try await session.loadManifest()
        manifest.items.removeAll { $0.id == id }
        try await session.persistManifest(manifest)
        try? FileManager.default.removeItem(at: VaultPaths.blobURL(for: id))
        try? FileManager.default.removeItem(at: VaultPaths.thumbURL(for: id))
    }

    /// Replaces an existing image blob/thumbnail while keeping the same vault id.
    @discardableResult
    func replaceImageData(_ data: Data, for item: VaultItem, displayName: String) async throws -> VaultItem {
        guard item.mediaType == .image else { throw SecurityError.invalidBlob }

        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("jpg")
        try data.write(to: temp, options: [.atomic, .completeFileProtection])
        defer { try? FileManager.default.removeItem(at: temp) }

        let size = Int64(data.count)
        let isLarge = size >= largeThreshold
        try await session.encryptFile(from: temp, fileID: item.id, large: isLarge)

        if let thumb = downsampleImage(at: temp, maxPixel: 400) {
            let encryptedThumb = try await session.encryptPayload(thumb, fileID: item.id)
            try VaultPaths.writeProtected(encryptedThumb, to: VaultPaths.thumbURL(for: item.id))
        }

        var updated = item
        updated.displayName = displayName
        updated.byteSize = size
        updated.isLarge = isLarge
        updated.uti = UTType.jpeg.identifier
        updated.sourceLocalIdentifier = nil

        var manifest = try await session.loadManifest()
        if let index = manifest.items.firstIndex(where: { $0.id == item.id }) {
            manifest.items[index] = updated
        } else {
            manifest.items.append(updated)
        }
        try await session.persistManifest(manifest)
        return updated
    }

    func decryptItemData(_ item: VaultItem) async throws -> Data {
        try await session.decryptFile(fileID: item.id, large: item.isLarge)
    }

    func loadThumbnail(_ id: UUID) async throws -> Data? {
        let url = VaultPaths.thumbURL(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let encrypted = try Data(contentsOf: url)
        return try await session.decryptPayload(encrypted, fileID: id)
    }

    private func makeThumbnail(from url: URL, type: VaultMediaType) async -> Data? {
        switch type {
        case .image:
            return downsampleImage(at: url, maxPixel: 400)
        case .video:
            return await videoThumbnail(at: url)
        case .file:
            return nil
        }
    }

    private func downsampleImage(at url: URL, maxPixel: CGFloat) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.7)
    }

    private func videoThumbnail(at url: URL) async -> Data? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 400, height: 400)
        do {
            let cgImage = try await generator.image(at: .zero).image
            return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.7)
        } catch {
            return nil
        }
    }
}
