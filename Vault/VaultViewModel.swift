import SwiftUI
import Photos
import PhotosUI
import UniformTypeIdentifiers
import AVKit
import AVFoundation

enum VaultLibraryFilter: Equatable, Hashable {
    case all
    case favourites
    case folder(UUID)
}

@MainActor
@Observable
final class VaultViewModel {
    var items: [VaultItem] = []
    var folders: [VaultFolder] = []
    var isLoading = false
    var errorText: String?
    var pendingDeleteIdentifiers: [String] = []
    var showDeleteOriginals = false
    var showRecentlyDeletedReminder = false
    /// Source URLs of files imported from the Files app, kept only long enough to offer
    /// deleting the originals.
    var pendingFileDeleteURLs: [URL] = []
    var showDeleteImportedFiles = false
    var showFilesRecentlyDeletedReminder = false
    var pendingVaultDeleteItem: VaultItem?
    var notice: String?
    var selectedItem: VaultItem?
    var infoItem: VaultItem?
    var editItem: VaultItem?
    var pendingMoveItem: VaultItem?
    var renameTarget: RenameTarget?
    var exportWarning: ExportWarning?
    var shareURLs: [URL] = []
    var thumbnailCache: [UUID: UIImage] = [:]
    var libraryFilter: VaultLibraryFilter = .all

    private let store: VaultStore
    private let paths: VaultPaths
    private var stateGeneration = 0

    init(store: VaultStore = .shared, paths: VaultPaths = VaultPaths()) {
        self.store = store
        self.paths = paths
    }

    enum RenameTarget: Identifiable, Equatable {
        case item(VaultItem)
        case folder(VaultFolder)
        case newFolder(parentID: UUID?)

        var id: String {
            switch self {
            case .item(let item): "item-\(item.id)"
            case .folder(let folder): "folder-\(folder.id)"
            case .newFolder(let parentID): "new-\(parentID?.uuidString ?? "root")"
            }
        }

        var title: String {
            switch self {
            case .item: "Rename"
            case .folder: "Rename Folder"
            case .newFolder(let parentID): parentID == nil ? "New Folder" : "New Subfolder"
            }
        }

        var initialName: String {
            switch self {
            case .item(let item): item.displayName
            case .folder(let folder): folder.name
            case .newFolder: ""
            }
        }

        var confirmTitle: String {
            switch self {
            case .newFolder: "Create"
            default: "Save"
            }
        }
    }

    enum ExportWarning: Identifiable, Equatable {
        case share(VaultItem)
        case saveToPhotos(VaultItem)
        case restoreToPhotos(VaultItem)

        var id: String {
            switch self {
            case .share(let item): "share-\(item.id)"
            case .saveToPhotos(let item): "save-\(item.id)"
            case .restoreToPhotos(let item): "restore-\(item.id)"
            }
        }

        var item: VaultItem {
            switch self {
            case .share(let item), .saveToPhotos(let item), .restoreToPhotos(let item): item
            }
        }

        var title: String {
            switch self {
            case .share: "Share outside Memory?"
            case .saveToPhotos: "Save to Photos?"
            case .restoreToPhotos: "Restore to Photos?"
            }
        }

        var confirmTitle: String {
            switch self {
            case .share: "Share"
            case .saveToPhotos: "Save"
            case .restoreToPhotos: "Restore"
            }
        }

        /// Restoring hands the file back to Photos and drops the encrypted copy, so it needs a
        /// stronger warning than a plain export.
        var removesFromVault: Bool {
            if case .restoreToPhotos = self { return true }
            return false
        }
    }

    /// What happens to the files inside a folder that is being deleted.
    enum FolderItemDisposition {
        case unfile
        case moveTo(UUID?)
        case restoreToPhotos
        case deleteItems

        var isRestore: Bool {
            if case .restoreToPhotos = self { return true }
            return false
        }
    }

    var rootFolders: [VaultFolder] {
        folders.filter(\.isRoot).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func subfolders(of rootID: UUID) -> [VaultFolder] {
        folders.filter { $0.parentID == rootID }.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func folder(withID id: UUID) -> VaultFolder? {
        folders.first { $0.id == id }
    }

    /// Read-write access is what lets the picker hand back asset identifiers and lets us
    /// offer to delete the originals afterwards.
    func ensureLibraryAccess() async {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard current == .notDetermined else { return }
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    /// Prompts for camera access if needed. Returns false when the capture UI must not open.
    func ensureCameraAccess() async -> Bool {
        guard CameraCaptureView.isAvailable else {
            errorText = SecurityError.cameraUnavailable.localizedDescription
            return false
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        case .denied, .restricted:
            errorText = SecurityError.cameraAccessDenied.localizedDescription
            return false
        @unknown default:
            errorText = SecurityError.cameraUnavailable.localizedDescription
            return false
        }
    }

    /// Encrypts a camera capture into Memory. The capture is never written to Photos.
    func importCapturedMedia(_ capture: CameraCapture) async {
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }
        let destinationFolder: UUID? = {
            if case .folder(let id) = libraryFilter { return id }
            return nil
        }()

        do {
            try Task.checkCancellation()
            let item = try await Self.importCapture(
                capture,
                store: store,
                folderID: destinationFolder
            )
            guard generation == stateGeneration else { return }
            await refresh()
            guard generation == stateGeneration else { return }
            notice = item.mediaType == .video
                ? "Video saved to Memory."
                : "Photo saved to Memory."
            Haptics.success()
        } catch is CancellationError {
            return
        } catch {
            guard generation == stateGeneration else { return }
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    private static func importCapture(
        _ capture: CameraCapture,
        store: VaultStore,
        folderID: UUID?
    ) async throws -> VaultItem {
        switch capture {
        case .photo(let data):
            let url = try await VaultTemporaryFiles.shared.makeURL(filename: "Photo.jpg")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            do {
                let name = "Photo \(Date().formatted(date: .abbreviated, time: .shortened))"
                let item = try await store.importFile(
                    from: url,
                    displayName: name,
                    uti: .jpeg,
                    sourceLocalIdentifier: nil,
                    folderID: folderID
                )
                await VaultTemporaryFiles.shared.remove(url)
                return item
            } catch {
                await VaultTemporaryFiles.shared.remove(url)
                throw error
            }

        case .video(let cameraURL):
            // Copy into the vault's protected temp folder, then encrypt. The camera's own
            // tmp file is removed so nothing remains outside Memory.
            let imported = try await VaultTemporaryFiles.shared.copyImportedFile(from: cameraURL)
            defer { try? FileManager.default.removeItem(at: cameraURL) }
            do {
                let name = "Video \(Date().formatted(date: .abbreviated, time: .shortened))"
                let uti = imported.contentType.conforms(to: .movie) ? imported.contentType : .mpeg4Movie
                let item = try await store.importFile(
                    from: imported.url,
                    displayName: name,
                    uti: uti,
                    sourceLocalIdentifier: nil,
                    folderID: folderID
                )
                await VaultTemporaryFiles.shared.remove(imported.url)
                return item
            } catch {
                await VaultTemporaryFiles.shared.remove(imported.url)
                throw error
            }
        }
    }

    func refresh() async {
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }
        do {
            async let loadedItems = store.listItems()
            async let loadedFolders = store.listFolders()
            let refreshedItems = try await loadedItems
            let refreshedFolders = try await loadedFolders
            guard generation == stateGeneration else { return }
            items = refreshedItems
            folders = refreshedFolders
            pruneInvalidFilter()
            await loadThumbnails(for: Array(items.prefix(40)))
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func pruneInvalidFilter() {
        if case .folder(let id) = libraryFilter, folder(withID: id) == nil {
            libraryFilter = .all
        }
    }

    /// Drops decrypted UI state immediately when the session locks. The generation prevents
    /// an older refresh or thumbnail task from repopulating that state after the drop.
    func prepareForLock() {
        stateGeneration += 1
        items = []
        folders = []
        thumbnailCache.removeAll()
        selectedItem = nil
        infoItem = nil
        editItem = nil
        pendingMoveItem = nil
        renameTarget = nil
        exportWarning = nil
        let oldShareURLs = shareURLs
        shareURLs = []
        pendingDeleteIdentifiers = []
        pendingFileDeleteURLs = []
        pendingVaultDeleteItem = nil
        showDeleteOriginals = false
        showRecentlyDeletedReminder = false
        showDeleteImportedFiles = false
        showFilesRecentlyDeletedReminder = false
        notice = nil
        errorText = nil
        isLoading = false
        Task {
            for url in oldShareURLs {
                await VaultTemporaryFiles.shared.remove(url)
            }
        }
    }

    func displayedItems(mediaType: VaultMediaType?) -> [VaultItem] {
        let filtered = items.filter { item in
            if let mediaType, item.mediaType != mediaType { return false }
            switch libraryFilter {
            case .all:
                return !item.isHiddenFromLibrary
            case .favourites:
                return item.isFavorite && !item.isHiddenFromLibrary
            case .folder(let id):
                return item.folderID == id
            }
        }
        return filtered.sorted {
            if $0.isFavorite != $1.isFavorite { return $0.isFavorite && !$1.isFavorite }
            return $0.createdAt > $1.createdAt
        }
    }

    func importPickerItems(_ results: [PhotosPickerItem]) async {
        guard !results.isEmpty else { return }
        let generation = stateGeneration
        let store = self.store
        isLoading = true
        defer { isLoading = false }
        var importedIDs: [String] = []
        var failureCount = 0
        var wasCancelled = false
        let destinationFolder: UUID? = {
            if case .folder(let id) = libraryFilter { return id }
            return nil
        }()

        var successCount = 0
        // Catch per-item failures so one bad asset can't cancel the rest of the batch.
        await withTaskGroup(of: Result<(VaultItem, String?), Error>.self) { group in
            var index = 0
            var inFlight = 0
            let maxConcurrent = 3

            while index < results.count || inFlight > 0 {
                while index < results.count, inFlight < maxConcurrent {
                    let result = results[index]
                    index += 1
                    inFlight += 1
                    group.addTask {
                        do {
                            return .success(
                                try await Self.importOne(
                                    result,
                                    store: store,
                                    folderID: destinationFolder
                                )
                            )
                        } catch {
                            return .failure(error)
                        }
                    }
                }

                if let outcome = await group.next() {
                    inFlight -= 1
                    switch outcome {
                    case .success((_, let localID)):
                        successCount += 1
                        if let localID {
                            importedIDs.append(localID)
                        }
                    case .failure(let error):
                        failureCount += 1
                        if error is CancellationError {
                            wasCancelled = true
                        }
                    }
                }
            }
        }

        guard generation == stateGeneration else { return }
        await refresh()
        guard generation == stateGeneration else { return }

        if wasCancelled {
            if successCount > 0 {
                notice = "Imported \(successCount) item(s) before the import was cancelled."
            }
            return
        }

        if failureCount == 0 {
            if !importedIDs.isEmpty {
                pendingDeleteIdentifiers = importedIDs
                showDeleteOriginals = true
            } else if PHPhotoLibrary.authorizationStatus(for: .readWrite) != .authorized {
                notice = "Imported. To also remove the originals, allow full photo library access for this app in Settings."
            }
            Haptics.success()
        } else if successCount > 0 {
            notice = "Imported \(successCount) item(s). Some selected items could not be imported."
            if !importedIDs.isEmpty {
                pendingDeleteIdentifiers = importedIDs
                showDeleteOriginals = true
            }
            Haptics.error()
        } else {
            errorText = "Couldn't import the selected items. Try again."
            Haptics.error()
        }
    }

    private static func importOne(
        _ item: PhotosPickerItem,
        store: VaultStore,
        folderID: UUID?
    ) async throws -> (VaultItem, String?) {
        try Task.checkCancellation()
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
            let url = try await VaultTemporaryFiles.shared.makeURL(
                filename: "\(UUID().uuidString).\(ext)"
            )
            try data.write(to: url, options: [.completeFileProtection])
            temp = url
        } else {
            throw SecurityError.fileNotFound
        }

        do {
            let name = "Item \(Date().formatted(date: .abbreviated, time: .shortened))"
            let vaultItem = try await store.importFile(
                from: temp,
                displayName: name,
                uti: uti,
                sourceLocalIdentifier: localID,
                folderID: folderID
            )
            await VaultTemporaryFiles.shared.remove(temp)
            return (vaultItem, localID)
        } catch {
            await VaultTemporaryFiles.shared.remove(temp)
            throw error
        }
    }

    func importFileURLs(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        let generation = stateGeneration
        let store = self.store
        isLoading = true
        defer { isLoading = false }
        let destinationFolder: UUID? = {
            if case .folder(let id) = libraryFilter { return id }
            return nil
        }()
        var importedSources: [URL] = []
        var failureCount = 0
        var wasCancelled = false

        await withTaskGroup(of: Result<URL, Error>.self) { group in
            var index = 0
            var inFlight = 0
            let maxConcurrent = 2

            while index < urls.count || inFlight > 0 {
                while index < urls.count, inFlight < maxConcurrent {
                    let url = urls[index]
                    index += 1
                    inFlight += 1
                    group.addTask {
                        do {
                            _ = try await Self.importOneFileURL(
                                url,
                                store: store,
                                folderID: destinationFolder
                            )
                            return .success(url)
                        } catch {
                            return .failure(error)
                        }
                    }
                }

                if let outcome = await group.next() {
                    inFlight -= 1
                    switch outcome {
                    case .success(let sourceURL):
                        importedSources.append(sourceURL)
                    case .failure(let error):
                        failureCount += 1
                        if error is CancellationError {
                            wasCancelled = true
                        }
                    }
                }
            }
        }

        guard generation == stateGeneration else { return }
        await refresh()
        guard generation == stateGeneration else { return }

        if wasCancelled {
            if !importedSources.isEmpty {
                notice = "Imported \(importedSources.count) file(s) before the import was cancelled."
            }
            return
        }

        if failureCount == 0 {
            notice = importedSources.count == 1
                ? "Imported 1 file."
                : "Imported \(importedSources.count) files."
            Haptics.success()
            if !importedSources.isEmpty {
                pendingFileDeleteURLs = importedSources
                showDeleteImportedFiles = true
            }
        } else if !importedSources.isEmpty {
            notice = "Imported \(importedSources.count) file(s). Some selected files could not be imported."
            pendingFileDeleteURLs = importedSources
            showDeleteImportedFiles = true
            Haptics.error()
        } else {
            errorText = "Couldn't import the selected files. Try again."
            Haptics.error()
        }
    }

    private static func importOneFileURL(
        _ sourceURL: URL,
        store: VaultStore,
        folderID: UUID?
    ) async throws -> VaultItem {
        try Task.checkCancellation()
        let imported = try await VaultTemporaryFiles.shared.copyImportedFile(from: sourceURL)
        do {
            let item = try await store.importFile(
                from: imported.url,
                displayName: imported.filename,
                uti: imported.contentType,
                sourceLocalIdentifier: nil,
                folderID: folderID
            )
            await VaultTemporaryFiles.shared.remove(imported.url)
            return item
        } catch {
            await VaultTemporaryFiles.shared.remove(imported.url)
            throw error
        }
    }

    func keepImportedOriginals() {
        showDeleteImportedFiles = false
        pendingFileDeleteURLs = []
    }

    func deleteImportedOriginals() async {
        let urls = pendingFileDeleteURLs
        showDeleteImportedFiles = false
        pendingFileDeleteURLs = []
        guard !urls.isEmpty else { return }

        isLoading = true
        defer { isLoading = false }

        let outcome = await ImportedFileDeleter.shared.deleteOriginals(at: urls)
        if outcome.isCompleteSuccess {
            let noun = outcome.deleted.count == 1 ? "original" : "originals"
            notice = "Deleted \(outcome.deleted.count) \(noun) from Files."
            showFilesRecentlyDeletedReminder = true
            Haptics.success()
        } else if outcome.deleted.isEmpty {
            Haptics.error()
            errorText = "Calc could not delete \(outcome.failed.count == 1 ? "that file" : "those files"). They may be read-only or stored somewhere it isn’t allowed to modify, so delete them in the Files app instead."
        } else {
            notice = "Deleted \(outcome.deleted.count) of \(outcome.deleted.count + outcome.failed.count). Delete the rest in the Files app — Calc isn’t allowed to modify where they’re stored."
            showFilesRecentlyDeletedReminder = true
            Haptics.warning()
        }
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
        let generation = stateGeneration
        let store = self.store
        await withTaskGroup(of: (UUID, UIImage?).self) { group in
            for item in items {
                if thumbnailCache[item.id] != nil { continue }
                group.addTask {
                    let image = await Self.loadThumbnailImage(item.id, store: store)
                    return (item.id, image)
                }
            }
            for await (id, image) in group {
                guard generation == stateGeneration else { return }
                if let image {
                    thumbnailCache[id] = image
                }
            }
        }
    }

    private static func loadThumbnailImage(_ id: UUID, store: VaultStore) async -> UIImage? {
        for attempt in 0..<3 {
            guard !Task.isCancelled else { return nil }
            if let data = try? await store.loadThumbnail(id),
               let image = UIImage(data: data) {
                return image
            }
            if attempt < 2 {
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        return nil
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
            notice = "Deletion cancelled. Originals were kept."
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

    // MARK: - Folders / favourites / rename

    func toggleFavorite(_ item: VaultItem) async {
        do {
            try await store.setFavorite(id: item.id, !item.isFavorite)
            await refresh()
            notice = item.isFavorite ? "Removed from Favourites." : "Added to Favourites."
            Haptics.keyTap()
        } catch {
            errorText = error.localizedDescription
        }
    }

    func toggleHiddenFromLibrary(_ item: VaultItem) async {
        do {
            let hidden = !item.isHiddenFromLibrary
            try await store.setHiddenFromLibrary(id: item.id, hidden)
            await refresh()
            notice = hidden
                ? "Hidden from All and Favourites."
                : "Shown in All and Favourites."
            Haptics.keyTap()
        } catch {
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    func moveItem(_ item: VaultItem, to folderID: UUID?) async {
        do {
            try await store.moveItem(id: item.id, folderID: folderID)
            await refresh()
            if let folderID, let folder = folder(withID: folderID) {
                notice = "Moved to \(folder.name)."
            } else {
                notice = "Removed from folder."
            }
            Haptics.success()
        } catch {
            errorText = error.localizedDescription
        }
    }

    func moveItems(_ items: [VaultItem], to folderID: UUID?) async {
        guard !items.isEmpty else { return }
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }
        do {
            try Task.checkCancellation()
            try await store.moveItems(ids: Set(items.map(\.id)), folderID: folderID)
            guard generation == stateGeneration else { return }
            await refresh()
            let noun = items.count == 1 ? "item" : "items"
            if let folderID, let folder = folder(withID: folderID) {
                notice = "Moved \(items.count) \(noun) to \(folder.name)."
            } else {
                notice = items.count == 1
                    ? "Removed 1 item from its folder."
                    : "Removed \(items.count) items from their folders."
            }
            Haptics.success()
        } catch is CancellationError {
            return
        } catch {
            guard generation == stateGeneration else { return }
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    func setFavourite(_ items: [VaultItem], _ isFavourite: Bool) async {
        guard !items.isEmpty else { return }
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }
        do {
            try Task.checkCancellation()
            try await store.setFavorite(ids: Set(items.map(\.id)), isFavourite)
            guard generation == stateGeneration else { return }
            await refresh()
            let noun = items.count == 1 ? "item" : "items"
            notice = isFavourite
                ? "Added \(items.count) \(noun) to Favourites."
                : "Removed \(items.count) \(noun) from Favourites."
            Haptics.success()
        } catch is CancellationError {
            return
        } catch {
            guard generation == stateGeneration else { return }
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    func setHidden(_ items: [VaultItem], _ isHidden: Bool) async {
        guard !items.isEmpty else { return }
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }
        do {
            try Task.checkCancellation()
            try await store.setHiddenFromLibrary(ids: Set(items.map(\.id)), isHidden)
            guard generation == stateGeneration else { return }
            await refresh()
            let noun = items.count == 1 ? "item" : "items"
            notice = isHidden
                ? "Hidden \(items.count) \(noun) from All and Favourites."
                : "Shown \(items.count) \(noun) in All and Favourites."
            Haptics.success()
        } catch is CancellationError {
            return
        } catch {
            guard generation == stateGeneration else { return }
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    func deleteItems(_ items: [VaultItem]) async {
        guard !items.isEmpty else { return }
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }
        do {
            try Task.checkCancellation()
            let ids = Set(items.map(\.id))
            try await store.deleteItems(ids)
            guard generation == stateGeneration else { return }
            for id in ids {
                thumbnailCache[id] = nil
            }
            await refresh()
            let noun = items.count == 1 ? "item" : "items"
            notice = "Deleted \(items.count) \(noun) from Memory."
            Haptics.warning()
        } catch is CancellationError {
            return
        } catch {
            guard generation == stateGeneration else { return }
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    func submitRename(name: String) async {
        guard let target = renameTarget else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        renameTarget = nil
        do {
            switch target {
            case .item(let item):
                try await store.renameItem(id: item.id, displayName: trimmed)
                notice = "Renamed."
            case .folder(let folder):
                try await store.renameFolder(id: folder.id, name: trimmed)
                notice = "Folder renamed."
            case .newFolder(let parentID):
                let folder = try await store.createFolder(name: trimmed, parentID: parentID)
                libraryFilter = .folder(folder.id)
                notice = "Folder created."
            }
            await refresh()
            Haptics.success()
        } catch {
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    /// Every item filed under a folder, including anything in its subfolders, since deleting a
    /// root folder takes its children with it.
    func items(in folder: VaultFolder) -> [VaultItem] {
        let scope = Set([folder.id] + subfolders(of: folder.id).map(\.id))
        return items.filter { item in
            guard let folderID = item.folderID else { return false }
            return scope.contains(folderID)
        }
    }

    func deleteFolder(
        _ doomed: VaultFolder,
        disposition: FolderItemDisposition = .unfile
    ) async {
        isLoading = true
        defer { isLoading = false }

        let affected = items(in: doomed)
        var processed = 0
        do {
            switch disposition {
            case .unfile:
                // `store.deleteFolder` already unfiles anything left behind.
                break

            case .moveTo(let destination):
                for item in affected {
                    try await store.moveItem(id: item.id, folderID: destination)
                    processed += 1
                }

            case .restoreToPhotos:
                for item in affected {
                    try await VaultTempExport.saveToPhotoLibrary(item: item, store: store)
                    try await store.deleteItem(item.id)
                    thumbnailCache[item.id] = nil
                    processed += 1
                }

            case .deleteItems:
                for item in affected {
                    try await store.deleteItem(item.id)
                    thumbnailCache[item.id] = nil
                    processed += 1
                }
            }

            let childIDs = Set(subfolders(of: doomed.id).map(\.id))
            try await store.deleteFolder(id: doomed.id)
            if case .folder(let id) = libraryFilter, id == doomed.id || childIDs.contains(id) {
                libraryFilter = .all
            }
            await refresh()
            notice = deletionNotice(for: disposition, count: affected.count)
            Haptics.warning()
        } catch {
            await refresh()
            if processed > 0 {
                notice = "Operation partially completed: \(processed) of \(affected.count) item(s) processed. Try again for the remaining items."
            } else {
                errorText = error.localizedDescription
            }
            Haptics.error()
        }
    }

    private func deletionNotice(for disposition: FolderItemDisposition, count: Int) -> String {
        let noun = count == 1 ? "item" : "items"
        switch disposition {
        case .unfile:
            return count == 0
                ? "Folder deleted."
                : "Folder deleted. \(count) \(noun) kept in Memory."
        case .moveTo(let destination):
            if let destination, let folder = folder(withID: destination) {
                return "Folder deleted. \(count) \(noun) moved to \(folder.name)."
            }
            return "Folder deleted. \(count) \(noun) kept in Memory."
        case .restoreToPhotos:
            return "Folder deleted. \(count) \(noun) restored to Photos."
        case .deleteItems:
            return "Folder and \(count) \(noun) deleted."
        }
    }

    // MARK: - Export / copy

    func confirmExport() async {
        guard let warning = exportWarning else { return }
        exportWarning = nil
        switch warning {
        case .share(let item):
            await prepareShare([item])
        case .saveToPhotos(let item):
            await saveToPhotos([item])
        case .restoreToPhotos(let item):
            await restoreToPhotos([item])
        }
    }

    /// Hands the file back to Photos and then drops the encrypted copy.
    func restoreToPhotos(_ items: [VaultItem]) async {
        guard !items.isEmpty else { return }
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }

        var restored = 0
        var lastError: Error?
        for item in items {
            guard generation == stateGeneration else { return }
            do {
                try Task.checkCancellation()
                try await VaultTempExport.saveToPhotoLibrary(item: item, store: store)
                // Locking after Photos accepts the copy must keep the encrypted original.
                guard generation == stateGeneration else { return }
                // Only remove the encrypted item after its own Photos save succeeds.
                try await store.deleteItem(item.id)
                thumbnailCache[item.id] = nil
                restored += 1
            } catch is CancellationError {
                break
            } catch {
                lastError = error
            }
        }

        guard generation == stateGeneration else { return }
        if restored > 0 {
            await refresh()
        }
        reportBulkExport(
            completed: restored,
            total: items.count,
            successVerb: "restored to Photos and removed from Memory",
            lastError: lastError
        )
        if restored == items.count {
            Haptics.success()
        } else {
            Haptics.error()
        }
    }

    func prepareShare(_ items: [VaultItem]) async {
        guard !items.isEmpty else { return }
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }
        do {
            let urls = try await VaultTempExport.decryptToTempFiles(items, store: store)
            guard generation == stateGeneration else {
                await VaultTempExport.removeTempFiles(urls)
                return
            }
            shareURLs = urls
        } catch {
            guard generation == stateGeneration else { return }
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    func saveToPhotos(_ items: [VaultItem]) async {
        guard !items.isEmpty else { return }
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }

        var saved = 0
        var lastError: Error?
        for item in items {
            guard generation == stateGeneration else { return }
            do {
                try Task.checkCancellation()
                try await VaultTempExport.saveToPhotoLibrary(item: item, store: store)
                guard generation == stateGeneration else { return }
                saved += 1
            } catch is CancellationError {
                break
            } catch {
                lastError = error
            }
        }

        guard generation == stateGeneration else { return }
        reportBulkExport(
            completed: saved,
            total: items.count,
            successVerb: "saved to Photos",
            lastError: lastError
        )
        if saved == items.count {
            Haptics.success()
        } else {
            Haptics.error()
        }
    }

    func finishShare() {
        let urls = shareURLs
        shareURLs = []
        Task { await VaultTempExport.removeTempFiles(urls) }
    }

    private func reportBulkExport(
        completed: Int,
        total: Int,
        successVerb: String,
        lastError: Error?
    ) {
        let noun = completed == 1 ? "item" : "items"
        if completed == total {
            notice = "\(completed) \(noun) \(successVerb)."
        } else if completed > 0 {
            notice = "\(completed) of \(total) items \(successVerb). The remaining items could not be processed."
        } else if let lastError {
            errorText = lastError.localizedDescription
        } else {
            notice = "Operation cancelled."
        }
    }

    func copyImageToPasteboard(_ item: VaultItem) async {
        guard item.mediaType == .image else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await store.decryptItemData(item)
            guard let image = UIImage(data: data) else { throw SecurityError.invalidBlob }
            let seconds = VaultConfig.load(from: paths).clipboardClearSeconds
            SecurePasteboard.copyImage(image, clearAfter: seconds)
            if seconds > 0 {
                notice = "Copied. Clipboard clears in \(Self.formatTTL(seconds))."
            } else {
                notice = "Copied to clipboard."
            }
            Haptics.success()
        } catch {
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    private static func formatTTL(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)s" }
        if seconds % 60 == 0 { return "\(seconds / 60)m" }
        return "\(seconds)s"
    }
}

/// Copies picker file representations into a temp location we own.
struct ImportedFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .data) { file in
            SentTransferredFile(file.url)
        } importing: { received in
            let ext = received.file.pathExtension
            let dest = try VaultTemporaryFiles.makeURLSync(
                filename: ext.isEmpty ? UUID().uuidString : "\(UUID().uuidString).\(ext)"
            )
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
            let ext = received.file.pathExtension.isEmpty ? "jpg" : received.file.pathExtension
            let dest = try VaultTemporaryFiles.makeURLSync(
                filename: "\(UUID().uuidString).\(ext)"
            )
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
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = try VaultTemporaryFiles.makeURLSync(
                filename: "\(UUID().uuidString).\(ext)"
            )
            try FileManager.default.copyItem(at: received.file, to: dest)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: dest.path
            )
            return ImportedFile(url: dest)
        }
    }
}
