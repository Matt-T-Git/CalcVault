import Foundation
import UIKit
import UniformTypeIdentifiers
import ImageIO
import AVFoundation
import PDFKit

actor VaultStore {
    static let shared = VaultStore()

    let session: VaultCryptoSession
    private let paths: VaultPaths
    private let largeThreshold: Int64 = 8 * 1024 * 1024 // 8 MB → chunked path
    /// Gates read-modify-write manifest updates so concurrent imports can't lose items
    /// across `await` suspension points (actor reentrancy).
    private var isMutatingManifest = false
    private var manifestMutationWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        session: VaultCryptoSession = .shared,
        paths: VaultPaths = VaultPaths()
    ) {
        self.session = session
        self.paths = paths
    }

    /// Serializes manifest load → mutate → persist so overlapping callers never
    /// persist a stale snapshot that drops another caller's changes.
    private func mutateManifest<T: Sendable>(
        _ operation: (inout VaultManifest) async throws -> T
    ) async throws -> T {
        while isMutatingManifest {
            await withCheckedContinuation { continuation in
                manifestMutationWaiters.append(continuation)
            }
        }
        isMutatingManifest = true
        defer {
            isMutatingManifest = false
            if !manifestMutationWaiters.isEmpty {
                manifestMutationWaiters.removeFirst().resume()
            }
        }

        var manifest = try await loadManifestMigratingAudio()
        let result = try await operation(&manifest)
        try await session.persistManifest(manifest)
        return result
    }

    /// Promotes legacy `.file` audio items and persists when the type map changed.
    private func loadManifestMigratingAudio() async throws -> VaultManifest {
        var manifest = try await session.loadManifest()
        if manifest.migrateLegacyAudioItems() {
            try await session.persistManifest(manifest)
        }
        return manifest
    }

    func listItems() async throws -> [VaultItem] {
        let manifest = try await loadManifestMigratingAudio()
        return manifest.items.sorted { $0.createdAt > $1.createdAt }
    }

    func listFolders() async throws -> [VaultFolder] {
        let manifest = try await loadManifestMigratingAudio()
        return manifest.folders.sorted {
            if $0.parentID != $1.parentID {
                return ($0.parentID?.uuidString ?? "") < ($1.parentID?.uuidString ?? "")
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    @discardableResult
    func createFolder(name: String, parentID: UUID? = nil) async throws -> VaultFolder {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SecurityError.invalidFolder(String(localized: "Folder name can’t be empty.")) }

        let folder = VaultFolder(name: trimmed, parentID: parentID)
        try await mutateManifest { manifest in
            if let parentID {
                guard let parent = manifest.folders.first(where: { $0.id == parentID }) else {
                    throw SecurityError.invalidFolder(String(localized: "Parent folder not found."))
                }
                guard parent.isRoot else {
                    throw SecurityError.invalidFolder(String(localized: "Folders can only nest one level deep."))
                }
            }
            manifest.folders.append(folder)
        }
        return folder
    }

    func renameFolder(id: UUID, name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SecurityError.invalidFolder(String(localized: "Folder name can’t be empty.")) }

        try await mutateManifest { manifest in
            guard let index = manifest.folders.firstIndex(where: { $0.id == id }) else {
                throw SecurityError.invalidFolder(String(localized: "Folder not found."))
            }
            manifest.folders[index].name = trimmed
        }
    }

    func deleteFolder(id: UUID) async throws {
        try await mutateManifest { manifest in
            guard manifest.folders.contains(where: { $0.id == id }) else {
                throw SecurityError.invalidFolder(String(localized: "Folder not found."))
            }

            let removedIDs = Set(
                [id] + manifest.folders.filter { $0.parentID == id }.map(\.id)
            )
            manifest.folders.removeAll { removedIDs.contains($0.id) }
            for i in manifest.items.indices where manifest.items[i].folderID.map(removedIDs.contains) == true {
                manifest.items[i].folderID = nil
                manifest.items[i].isHiddenFromLibrary = false
            }
        }
    }

    func renameItem(id: UUID, displayName: String) async throws {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SecurityError.invalidFolder(String(localized: "Name can’t be empty.")) }

        try await mutateManifest { manifest in
            guard let index = manifest.items.firstIndex(where: { $0.id == id }) else {
                throw SecurityError.fileNotFound
            }
            manifest.items[index].displayName = trimmed
        }
    }

    func setFavorite(id: UUID, _ isFavorite: Bool) async throws {
        try await mutateManifest { manifest in
            guard let index = manifest.items.firstIndex(where: { $0.id == id }) else {
                throw SecurityError.fileNotFound
            }
            manifest.items[index].isFavorite = isFavorite
        }
    }

    func setThumbnailBlurred(id: UUID, _ isBlurred: Bool) async throws {
        try await mutateManifest { manifest in
            guard let index = manifest.items.firstIndex(where: { $0.id == id }) else {
                throw SecurityError.fileNotFound
            }
            guard manifest.items[index].mediaType.supportsThumbnailBlur else { return }
            manifest.items[index].isThumbnailBlurred = isBlurred
        }
    }

    func setThumbnailBlurred(ids: Set<UUID>, _ isBlurred: Bool) async throws {
        guard !ids.isEmpty else { return }
        try await mutateManifest { manifest in
            try validateItemIDs(ids, in: manifest)
            for index in manifest.items.indices where ids.contains(manifest.items[index].id) {
                guard manifest.items[index].mediaType.supportsThumbnailBlur else { continue }
                manifest.items[index].isThumbnailBlurred = isBlurred
            }
        }
    }

    func setFavorite(ids: Set<UUID>, _ isFavorite: Bool) async throws {
        guard !ids.isEmpty else { return }
        try await mutateManifest { manifest in
            try validateItemIDs(ids, in: manifest)
            for index in manifest.items.indices where ids.contains(manifest.items[index].id) {
                manifest.items[index].isFavorite = isFavorite
            }
        }
    }

    func setHiddenFromLibrary(id: UUID, _ isHidden: Bool) async throws {
        try await mutateManifest { manifest in
            guard let index = manifest.items.firstIndex(where: { $0.id == id }) else {
                throw SecurityError.fileNotFound
            }
            guard !isHidden || manifest.items[index].folderID != nil else {
                throw SecurityError.invalidFolder(String(localized: "Move this item into a folder before hiding it."))
            }
            manifest.items[index].isHiddenFromLibrary = isHidden
        }
    }

    func setHiddenFromLibrary(ids: Set<UUID>, _ isHidden: Bool) async throws {
        guard !ids.isEmpty else { return }
        try await mutateManifest { manifest in
            try validateItemIDs(ids, in: manifest)
            if isHidden {
                guard manifest.items
                    .filter({ ids.contains($0.id) })
                    .allSatisfy({ $0.folderID != nil }) else {
                    throw SecurityError.invalidFolder(String(localized: "Move every selected item into a folder before hiding them."))
                }
            }
            for index in manifest.items.indices where ids.contains(manifest.items[index].id) {
                manifest.items[index].isHiddenFromLibrary = isHidden
            }
        }
    }

    func moveItem(id: UUID, folderID: UUID?) async throws {
        try await mutateManifest { manifest in
            if let folderID {
                guard manifest.folders.contains(where: { $0.id == folderID }) else {
                    throw SecurityError.invalidFolder(String(localized: "Folder not found."))
                }
            }
            guard let index = manifest.items.firstIndex(where: { $0.id == id }) else {
                throw SecurityError.fileNotFound
            }
            manifest.items[index].folderID = folderID
            if folderID == nil {
                manifest.items[index].isHiddenFromLibrary = false
            }
        }
    }

    func moveItems(ids: Set<UUID>, folderID: UUID?) async throws {
        guard !ids.isEmpty else { return }
        try await mutateManifest { manifest in
            if let folderID {
                guard manifest.folders.contains(where: { $0.id == folderID }) else {
                    throw SecurityError.invalidFolder(String(localized: "Folder not found."))
                }
            }
            try validateItemIDs(ids, in: manifest)
            for index in manifest.items.indices where ids.contains(manifest.items[index].id) {
                manifest.items[index].folderID = folderID
                if folderID == nil {
                    manifest.items[index].isHiddenFromLibrary = false
                }
            }
        }
    }

    func importFile(
        from sourceURL: URL,
        displayName: String,
        uti: UTType,
        sourceLocalIdentifier: String?,
        folderID: UUID? = nil
    ) async throws -> VaultItem {
        try Task.checkCancellation()

        let values = try sourceURL.resourceValues(forKeys: [.fileSizeKey])
        let size = Int64(values.fileSize ?? 0)
        let isLarge = size >= largeThreshold || uti.vaultMediaType == .video
        let id = UUID()
        let blobURL = paths.blobURL(for: id)
        let stagedBlobURL = blobURL.appendingPathExtension("partial")
        var committed = false
        defer {
            try? FileManager.default.removeItem(at: stagedBlobURL)
            if !committed {
                try? FileManager.default.removeItem(at: blobURL)
                try? FileManager.default.removeItem(at: paths.thumbURL(for: id))
            }
        }

        // Encryption/thumbnail work can overlap across imports; only the manifest
        // commit below must be serialized.
        try await session.encryptFile(
            from: sourceURL,
            fileID: id,
            large: isLarge,
            destinationURL: stagedBlobURL
        )
        try FileManager.default.moveItem(at: stagedBlobURL, to: blobURL)

        let mediaType = uti.vaultMediaType
        var durationSeconds: Double?
        if mediaType == .video {
            let (thumb, duration) = await videoThumbnailAndDuration(at: sourceURL)
            durationSeconds = duration
            if let thumb {
                let encryptedThumb = try await session.encryptPayload(thumb, fileID: id)
                try VaultPaths.writeProtected(encryptedThumb, to: paths.thumbURL(for: id))
            }
        } else if let thumb = await makeThumbnail(from: sourceURL, type: mediaType, uti: uti) {
            let encryptedThumb = try await session.encryptPayload(thumb, fileID: id)
            try VaultPaths.writeProtected(encryptedThumb, to: paths.thumbURL(for: id))
        }

        let item = VaultItem(
            id: id,
            displayName: displayName,
            mediaType: mediaType,
            byteSize: size,
            uti: uti.identifier,
            isLarge: isLarge,
            sourceLocalIdentifier: sourceLocalIdentifier,
            folderID: folderID,
            durationSeconds: durationSeconds
        )

        try await mutateManifest { manifest in
            if let folderID {
                guard manifest.folders.contains(where: { $0.id == folderID }) else {
                    throw SecurityError.invalidFolder(String(localized: "Folder not found."))
                }
            }
            manifest.items.append(item)
        }
        committed = true
        return item
    }

    func clearSourceIdentifiers() async throws {
        try await mutateManifest { manifest in
            for i in manifest.items.indices {
                manifest.items[i].sourceLocalIdentifier = nil
            }
        }
    }

    func deleteItem(_ id: UUID) async throws {
        try await mutateManifest { manifest in
            manifest.items.removeAll { $0.id == id }
        }
        try? FileManager.default.removeItem(at: paths.blobURL(for: id))
        try? FileManager.default.removeItem(at: paths.thumbURL(for: id))
    }

    func deleteItems(_ ids: Set<UUID>) async throws {
        guard !ids.isEmpty else { return }
        try await mutateManifest { manifest in
            try validateItemIDs(ids, in: manifest)
            manifest.items.removeAll { ids.contains($0.id) }
        }
        // Persist first: encrypted files must remain available if committing the manifest fails.
        for id in ids {
            try? FileManager.default.removeItem(at: paths.blobURL(for: id))
            try? FileManager.default.removeItem(at: paths.thumbURL(for: id))
        }
    }

    private func validateItemIDs(_ ids: Set<UUID>, in manifest: VaultManifest) throws {
        let existing = Set(manifest.items.lazy.map(\.id))
        guard ids.isSubset(of: existing) else {
            throw SecurityError.fileNotFound
        }
    }

    /// Replaces an existing image blob/thumbnail while keeping the same vault id.
    @discardableResult
    func replaceImageData(_ data: Data, for item: VaultItem, displayName: String) async throws -> VaultItem {
        guard item.mediaType == .image else { throw SecurityError.invalidBlob }

        let temp = try await VaultTemporaryFiles.shared.makeURL(filename: "\(UUID().uuidString).jpg")
        try data.write(to: temp, options: [.atomic, .completeFileProtection])
        do {
            let size = Int64(data.count)
            let isLarge = size >= largeThreshold
            try await session.encryptFile(from: temp, fileID: item.id, large: isLarge)

            if let thumb = downsampleImage(at: temp, maxPixel: 400) {
                let encryptedThumb = try await session.encryptPayload(thumb, fileID: item.id)
                try VaultPaths.writeProtected(encryptedThumb, to: paths.thumbURL(for: item.id))
            }

            var updated = item
            updated.displayName = displayName
            updated.byteSize = size
            updated.isLarge = isLarge
            updated.uti = UTType.jpeg.identifier
            updated.sourceLocalIdentifier = nil

            try await mutateManifest { manifest in
                if let index = manifest.items.firstIndex(where: { $0.id == item.id }) {
                    manifest.items[index] = updated
                } else {
                    manifest.items.append(updated)
                }
            }
            await VaultTemporaryFiles.shared.remove(temp)
            return updated
        } catch {
            await VaultTemporaryFiles.shared.remove(temp)
            throw error
        }
    }

    /// Stores an edited JPEG as its own vault item in the original's folder.
    @discardableResult
    func saveImageAsNewFile(_ data: Data, copying item: VaultItem) async throws -> VaultItem {
        guard item.mediaType == .image else { throw SecurityError.invalidBlob }

        let temp = try await VaultTemporaryFiles.shared.makeURL(filename: "\(UUID().uuidString).jpg")
        do {
            try data.write(to: temp, options: [.atomic, .completeFileProtection])
            let manifest = try await loadManifestMigratingAudio()
            let existing = Set(manifest.items.map(\.displayName))
            let name = Self.copyDisplayName(for: item.displayName, existing: existing)
            var imported = try await importFile(
                from: temp,
                displayName: name,
                uti: .jpeg,
                sourceLocalIdentifier: nil,
                folderID: item.folderID
            )
            if item.isHiddenFromLibrary, item.folderID != nil {
                try await setHiddenFromLibrary(id: imported.id, true)
                imported.isHiddenFromLibrary = true
            }
            await VaultTemporaryFiles.shared.remove(temp)
            return imported
        } catch {
            await VaultTemporaryFiles.shared.remove(temp)
            throw error
        }
    }

    /// "Photo copy", then "Photo copy 2", skipping names already in the vault.
    nonisolated static func copyDisplayName(for displayName: String, existing: Set<String>) -> String {
        let base = "\(displayName) copy"
        if !existing.contains(base) { return base }
        var number = 2
        while existing.contains("\(displayName) copy \(number)") {
            number += 1
        }
        return "\(displayName) copy \(number)"
    }

    /// Replaces an existing blob while keeping the vault id, type, and file format.
    @discardableResult
    func replaceItemFile(from url: URL, for item: VaultItem, displayName: String? = nil) async throws -> VaultItem {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        let size = Int64(values.fileSize ?? 0)
        let isLarge = size >= largeThreshold || item.mediaType == .video
        try await session.encryptFile(from: url, fileID: item.id, large: isLarge)

        var updated = item
        updated.byteSize = size
        updated.isLarge = isLarge
        if let displayName {
            let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                updated.displayName = trimmed
            }
        }
        if item.mediaType == .video {
            updated.durationSeconds = await videoDuration(at: url)
        }

        try await mutateManifest { manifest in
            if let index = manifest.items.firstIndex(where: { $0.id == item.id }) {
                manifest.items[index] = updated
            } else {
                throw SecurityError.fileNotFound
            }
        }
        return updated
    }

    /// Reads and persists duration for videos imported before durations were stored.
    @discardableResult
    func resolveVideoDuration(for item: VaultItem) async throws -> Double? {
        guard item.mediaType == .video else { return nil }
        if let existing = item.durationSeconds, existing > 0 { return existing }

        let fileExtension = (item.displayName as NSString).pathExtension
        let temp = try await VaultTemporaryFiles.shared.makeURL(
            filename: "\(item.id.uuidString)-duration.\(fileExtension.isEmpty ? "mp4" : fileExtension)"
        )
        defer { Task { await VaultTemporaryFiles.shared.remove(temp) } }
        try await decryptItem(item, to: temp)
        guard let seconds = await videoDuration(at: temp) else { return nil }

        try await mutateManifest { manifest in
            guard let index = manifest.items.firstIndex(where: { $0.id == item.id }) else {
                throw SecurityError.fileNotFound
            }
            manifest.items[index].durationSeconds = seconds
        }
        return seconds
    }

    func decryptItemData(_ item: VaultItem) async throws -> Data {
        try await session.decryptFile(fileID: item.id, large: item.isLarge)
    }

    func decryptItem(_ item: VaultItem, to destinationURL: URL) async throws {
        try await session.decryptFile(fileID: item.id, large: item.isLarge, to: destinationURL)
    }

    func loadThumbnail(_ id: UUID) async throws -> Data? {
        let url = paths.thumbURL(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let encrypted = try Data(contentsOf: url)
        return try await session.decryptPayload(encrypted, fileID: id)
    }

    private func makeThumbnail(from url: URL, type: VaultMediaType, uti: UTType) async -> Data? {
        switch type {
        case .image:
            return downsampleImage(at: url, maxPixel: 400)
        case .video:
            return await videoThumbnail(at: url)
        case .audio:
            return await audioArtworkThumbnail(at: url)
        case .password:
            return nil
        case .file:
            guard uti.conforms(to: .pdf),
                  let document = PDFDocument(url: url),
                  let page = document.page(at: 0) else { return nil }
            return page.thumbnail(
                of: CGSize(width: 400, height: 400),
                for: .cropBox
            ).jpegData(compressionQuality: 0.75)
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
        await videoThumbnailAndDuration(at: url).0
    }

    private func videoThumbnailAndDuration(at url: URL) async -> (Data?, Double?) {
        let asset = AVURLAsset(url: url)
        async let duration = videoDuration(asset: asset)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 400, height: 400)
        let thumb: Data?
        do {
            let cgImage = try await generator.image(at: .zero).image
            thumb = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.7)
        } catch {
            thumb = nil
        }
        return (thumb, await duration)
    }

    private func videoDuration(at url: URL) async -> Double? {
        await videoDuration(asset: AVURLAsset(url: url))
    }

    private func videoDuration(asset: AVURLAsset) async -> Double? {
        do {
            let duration = try await asset.load(.duration)
            guard duration.isNumeric, !duration.isIndefinite else { return nil }
            let seconds = duration.seconds
            guard seconds.isFinite, seconds > 0 else { return nil }
            return seconds
        } catch {
            return nil
        }
    }

    /// Embedded album art when present; otherwise the grid falls back to a waveform symbol.
    private func audioArtworkThumbnail(at url: URL) async -> Data? {
        let asset = AVURLAsset(url: url)
        do {
            let metadata = try await asset.load(.commonMetadata)
            for item in metadata where item.commonKey == .commonKeyArtwork {
                guard let data = try await item.load(.dataValue),
                      let image = UIImage(data: data) else { continue }
                return downsampleImage(image, maxPixel: 400)
            }
        } catch {
            return nil
        }
        return nil
    }

    private func downsampleImage(_ image: UIImage, maxPixel: CGFloat) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return image.jpegData(compressionQuality: 0.7) }
        let scale = min(maxPixel / longest, 1)
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.jpegData(compressionQuality: 0.7)
    }
}
