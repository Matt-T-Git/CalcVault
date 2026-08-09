import SwiftUI
import Photos
import PhotosUI
import UniformTypeIdentifiers
import AVKit

@MainActor
@Observable
final class VaultViewModel {
    var items: [VaultItem] = []
    var isLoading = false
    var errorText: String?
    var pendingDeleteIdentifiers: [String] = []
    var showDeleteOriginals = false
    var showRecentlyDeletedReminder = false
    var pendingVaultDeleteItem: VaultItem?
    var notice: String?
    var selectedItem: VaultItem?
    var infoItem: VaultItem?
    var editItem: VaultItem?
    var thumbnailCache: [UUID: UIImage] = [:]

    private let store = VaultStore.shared

    /// Read-write access is what lets the picker hand back asset identifiers and lets us
    /// offer to delete the originals afterwards.
    func ensureLibraryAccess() async {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard current == .notDetermined else { return }
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            items = try await store.listItems()
            await loadThumbnails(for: Array(items.prefix(40)))
        } catch {
            errorText = error.localizedDescription
        }
    }

    func importPickerItems(_ results: [PhotosPickerItem]) async {
        guard !results.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        var importedIDs: [String] = []

        do {
            try await withThrowingTaskGroup(of: (VaultItem, String?).self) { group in
                var index = 0
                var inFlight = 0
                let maxConcurrent = 3

                while index < results.count || inFlight > 0 {
                    while index < results.count, inFlight < maxConcurrent {
                        let result = results[index]
                        index += 1
                        inFlight += 1
                        group.addTask {
                            try await Self.importOne(result)
                        }
                    }

                    if let (_, localID) = try await group.next() {
                        inFlight -= 1
                        if let localID {
                            importedIDs.append(localID)
                        }
                    }
                }
            }

            await refresh()
            if !importedIDs.isEmpty {
                pendingDeleteIdentifiers = importedIDs
                showDeleteOriginals = true
            } else if PHPhotoLibrary.authorizationStatus(for: .readWrite) != .authorized {
                notice = "Imported. To also remove the originals, allow full photo library access for this app in Settings."
            }
            Haptics.success()
        } catch is CancellationError {
            // Ignore
        } catch {
            Haptics.error()
            errorText = error.localizedDescription
        }
    }

    private static func importOne(_ item: PhotosPickerItem) async throws -> (VaultItem, String?) {
        let uti = item.supportedContentTypes.first ?? .data
        let localID = item.itemIdentifier

        let temp: URL
        if uti.conforms(to: .movie) || uti.conforms(to: .video),
           let movie = try await item.loadTransferable(type: ImportedFile.self) {
            temp = movie.url
        } else if let file = try await item.loadTransferable(type: ImportedFile.self) {
            temp = file.url
        } else if let data = try await item.loadTransferable(type: Data.self) {
            let ext = uti.preferredFilenameExtension ?? "bin"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext)
            try data.write(to: url, options: [.completeFileProtection])
            temp = url
        } else {
            throw SecurityError.fileNotFound
        }

        defer { try? FileManager.default.removeItem(at: temp) }

        let name = "Item \(Date().formatted(date: .abbreviated, time: .shortened))"
        let vaultItem = try await VaultStore.shared.importFile(
            from: temp,
            displayName: name,
            uti: uti,
            sourceLocalIdentifier: localID
        )
        return (vaultItem, localID)
    }

    func deleteItem(_ item: VaultItem) async {
        do {
            try await store.deleteItem(item.id)
            thumbnailCache[item.id] = nil
            await refresh()
        } catch {
            errorText = error.localizedDescription
        }
    }

    func refreshAfterEdit(of item: VaultItem) async {
        thumbnailCache[item.id] = nil
        await refresh()
        notice = "Photo updated."
    }

    func loadThumbnails(for items: [VaultItem]) async {
        await withTaskGroup(of: (UUID, UIImage?).self) { group in
            for item in items {
                if thumbnailCache[item.id] != nil { continue }
                group.addTask {
                    let data = try? await VaultStore.shared.loadThumbnail(item.id)
                    let image = data.flatMap { UIImage(data: $0) }
                    return (item.id, image)
                }
            }
            for await (id, image) in group {
                if let image {
                    thumbnailCache[id] = image
                }
            }
        }
    }

    func deleteOriginals() async {
        let identifiers = pendingDeleteIdentifiers
        guard !identifiers.isEmpty else { return }
        do {
            _ = try await PhotoLibraryDeleter.deleteAssets(localIdentifiers: identifiers)
            Haptics.success()
            showRecentlyDeletedReminder = true
        } catch PhotoLibraryDeleter.DeletionError.cancelled {
            // User declined the system confirmation.
        } catch {
            Haptics.error()
            errorText = error.localizedDescription
        }
        await clearPendingSourceIDs()
    }

    func confirmVaultDelete(_ item: VaultItem) {
        pendingVaultDeleteItem = item
    }

    func performPendingVaultDelete() async {
        guard let item = pendingVaultDeleteItem else { return }
        pendingVaultDeleteItem = nil
        await deleteItem(item)
    }

    func clearPendingSourceIDs() async {
        pendingDeleteIdentifiers = []
        try? await store.clearSourceIdentifiers()
    }
}

/// Copies picker file representations into a temp location we own.
struct ImportedFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .data) { file in
            SentTransferredFile(file.url)
        } importing: { received in
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: dest)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: dest.path
            )
            return ImportedFile(url: dest)
        }

        FileRepresentation(contentType: .image) { file in
            SentTransferredFile(file.url)
        } importing: { received in
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "jpg" : received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: dest)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: dest.path
            )
            return ImportedFile(url: dest)
        }

        FileRepresentation(contentType: .movie) { file in
            SentTransferredFile(file.url)
        } importing: { received in
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: dest)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: dest.path
            )
            return ImportedFile(url: dest)
        }
    }
}
