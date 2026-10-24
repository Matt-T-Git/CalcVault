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
    /// Avoids decrypting the same video repeatedly while its duration is being resolved.
    private var durationBackfillIDs: Set<UUID> = []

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
            case .item: String(localized: "Rename")
            case .folder: String(localized: "Rename Folder")
            case .newFolder(let parentID): parentID == nil ? String(localized: "New Folder") : String(localized: "New Subfolder")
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
            case .newFolder: String(localized: "Create")
            default: String(localized: "Save")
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
            case .share: String(localized: "Share outside Memory?")
            case .saveToPhotos: String(localized: "Save to Photos?")
            case .restoreToPhotos: String(localized: "Restore to Photos?")
            }
        }

        var confirmTitle: String {
            switch self {
            case .share: String(localized: "Share")
            case .saveToPhotos: String(localized: "Save")
            case .restoreToPhotos: String(localized: "Restore")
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
                folderID: destinationFolder,
                paths: paths
            )
            guard generation == stateGeneration else { return }
            await refresh()
            guard generation == stateGeneration else { return }
            notice = item.mediaType == .video
                ? String(localized: "Video saved to Memory.")
                : String(localized: "Photo saved to Memory.")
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
        folderID: UUID?,
        paths: VaultPaths
    ) async throws -> VaultItem {
        switch capture {
        case .photo(let data):
            let photoData = try await preparedCapturePhoto(data, paths: paths)
            let url = try await VaultTemporaryFiles.shared.makeURL(filename: "Photo.jpg")
            try photoData.write(to: url, options: [.atomic, .completeFileProtection])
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
            let strippedURL = try await strippedCaptureVideo(from: imported.url, uti: imported.contentType, paths: paths)
            do {
                let name = "Video \(Date().formatted(date: .abbreviated, time: .shortened))"
                let uti = imported.contentType.conforms(to: .movie) ? imported.contentType : .mpeg4Movie
                let sourceURL = strippedURL ?? imported.url
                let item = try await store.importFile(
                    from: sourceURL,
                    displayName: name,
                    uti: uti,
                    sourceLocalIdentifier: nil,
                    folderID: folderID
                )
                await VaultTemporaryFiles.shared.remove(imported.url)
                if let strippedURL { await VaultTemporaryFiles.shared.remove(strippedURL) }
                return item
            } catch {
                await VaultTemporaryFiles.shared.remove(imported.url)
                if let strippedURL { await VaultTemporaryFiles.shared.remove(strippedURL) }
                throw error
            }
        }
    }

    /// Drops capture details from a camera JPEG when the setting is on. Pixel data is copied, not recompressed.
    private static func preparedCapturePhoto(_ data: Data, paths: VaultPaths) async throws -> Data {
        guard VaultConfig.load(from: paths).omitCaptureDetails else { return data }
        return try await ImageMetadataWriter.strippingCaptureDetails(from: data)
    }

    /// Returns a rewritten video without capture details, or nil when the setting is off.
    private static func strippedCaptureVideo(from url: URL, uti: UTType, paths: VaultPaths) async throws -> URL? {
        guard VaultConfig.load(from: paths).omitCaptureDetails else { return nil }
        let movieType = uti.conforms(to: .movie) ? uti : .mpeg4Movie
        let output = try await VaultTemporaryFiles.shared.makeURL(filename: "Video-stripped.mov")
        do {
            try await VideoMetadataWriter.strippingCaptureDetails(from: url, to: output, uti: movieType)
            return output
        } catch {
            await VaultTemporaryFiles.shared.remove(output)
            throw error
        }
    }

    func importPreparedFile(_ file: RemoteFileDownloader.File) async throws {
        let folderID: UUID? = {
            if case .folder(let id) = libraryFilter { return id }
            return nil
        }()
        do {
            let item = try await store.importFile(
                from: file.url,
                displayName: file.displayName,
                uti: file.contentType,
                sourceLocalIdentifier: nil,
                folderID: folderID
            )
            await VaultTemporaryFiles.shared.remove(file.url)
            await refresh()
            notice = item.mediaType == .video
                ? String(localized: "Video saved to Memory.")
                : item.mediaType == .image
                    ? String(localized: "Photo saved to Memory.")
                    : String(localized: "Saved to Memory.")
        } catch {
            await VaultTemporaryFiles.shared.remove(file.url)
            throw error
        }
    }

    func createTextDocument(markdown: Bool) async {
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }
        let folderID: UUID? = {
            if case .folder(let id) = libraryFilter { return id }
            return nil
        }()
        let ext = markdown ? "md" : "txt"
        let base = markdown ? "Markdown" : "Text"
        let name = uniqueDocumentName(base: base, ext: ext)
        let uti = UTType(filenameExtension: ext) ?? .plainText
        do {
            let url = try await VaultTemporaryFiles.shared.makeURL(filename: name)
            try Data().write(to: url, options: [.atomic, .completeFileProtection])
            let item = try await store.importFile(
                from: url,
                displayName: name,
                uti: uti,
                sourceLocalIdentifier: nil,
                folderID: folderID
            )
            await VaultTemporaryFiles.shared.remove(url)
            guard generation == stateGeneration else { return }
            await refresh()
            guard generation == stateGeneration else { return }
            selectedItem = item
            notice = markdown
                ? String(localized: "Markdown file created.")
                : String(localized: "Text file created.")
            Haptics.success()
        } catch is CancellationError {
            return
        } catch {
            guard generation == stateGeneration else { return }
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    private func uniqueDocumentName(base: String, ext: String) -> String {
        let existing = Set(items.map(\.displayName))
        let first = "\(base).\(ext)"
        if !existing.contains(first) { return first }
        var number = 2
        while existing.contains("\(base) \(number).\(ext)") {
            number += 1
        }
        return "\(base) \(number).\(ext)"
    }

    var currentFolderID: UUID? {
        if case .folder(let id) = libraryFilter { return id }
        return nil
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
        durationBackfillIDs.removeAll()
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
            guard item.mediaType != .password else { return false }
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
                notice = String(localized: "Imported \(successCount) items before the import was cancelled.")
            }
            return
        }

        if failureCount == 0 {
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if !importedIDs.isEmpty, status == .authorized || status == .notDetermined {
                pendingDeleteIdentifiers = importedIDs
                showDeleteOriginals = true
            } else if !PhotoLibraryDeleter.canDeleteOriginals(status) {
                notice = String(localized: "Imported. To also remove the originals, allow full photo library access for this app in Settings.")
            }
            Haptics.success()
        } else if successCount > 0 {
            notice = String(localized: "Imported \(successCount) items. Some selected items could not be imported.")
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if !importedIDs.isEmpty, status == .authorized || status == .notDetermined {
                pendingDeleteIdentifiers = importedIDs
                showDeleteOriginals = true
            }
            Haptics.error()
        } else {
            errorText = String(localized: "Couldn't import the selected items. Try again.")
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
            let name = Self.generatedDisplayName(for: uti)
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
        var importedTypes: [VaultMediaType] = []
        var failureCount = 0
        var wasCancelled = false

        await withTaskGroup(of: Result<(URL, VaultMediaType), Error>.self) { group in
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
                            let item = try await Self.importOneFileURL(
                                url,
                                store: store,
                                folderID: destinationFolder
                            )
                            return .success((url, item.mediaType))
                        } catch {
                            return .failure(error)
                        }
                    }
                }

                if let outcome = await group.next() {
                    inFlight -= 1
                    switch outcome {
                    case .success(let imported):
                        importedSources.append(imported.0)
                        importedTypes.append(imported.1)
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
                notice = Self.importedFilesNotice(
                    count: importedSources.count,
                    types: importedTypes,
                    cancelled: true,
                    partial: false
                )
            }
            return
        }

        if failureCount == 0 {
            notice = Self.importedFilesNotice(
                count: importedSources.count,
                types: importedTypes,
                cancelled: false,
                partial: false
            )
            Haptics.success()
            if !importedSources.isEmpty {
                pendingFileDeleteURLs = importedSources
                showDeleteImportedFiles = true
            }
        } else if !importedSources.isEmpty {
            notice = Self.importedFilesNotice(
                count: importedSources.count,
                types: importedTypes,
                cancelled: false,
                partial: true
            )
            pendingFileDeleteURLs = importedSources
            showDeleteImportedFiles = true
            Haptics.error()
        } else {
            errorText = String(localized: "Couldn't import the selected files. Try again.")
            Haptics.error()
        }
    }

    private static func generatedDisplayName(for uti: UTType) -> String {
        let date = Date().formatted(date: .abbreviated, time: .shortened)
        switch uti.vaultMediaType {
        case .image: return "Photo \(date)"
        case .video: return "Video \(date)"
        case .audio: return "Audio \(date)"
        case .file: return "Item \(date)"
        case .password: return "Password \(date)"
        }
    }

    private static func importedFilesNotice(
        count: Int,
        types: [VaultMediaType],
        cancelled: Bool,
        partial: Bool
    ) -> String {
        let allAudio = !types.isEmpty && types.allSatisfy { $0 == .audio }
        if allAudio {
            if cancelled {
                return String(localized: "Imported \(count) audio files before the import was cancelled.")
            }
            if partial {
                return String(localized: "Imported \(count) audio files. Some selected files could not be imported.")
            }
            return String(localized: "Imported \(count) audio files.")
        }
        if cancelled {
            return String(localized: "Imported \(count) files before the import was cancelled.")
        }
        if partial {
            return String(localized: "Imported \(count) files. Some selected files could not be imported.")
        }
        return String(localized: "Imported \(count) files.")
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
            notice = String(localized: "Deleted \(outcome.deleted.count) originals from Files.")
            showFilesRecentlyDeletedReminder = true
            Haptics.success()
        } else if outcome.deleted.isEmpty {
            Haptics.error()
            errorText = String(localized: "Calc could not delete those files. They may be read-only or stored somewhere it isn’t allowed to modify, so delete them in the Files app instead.")
        } else {
            notice = String(localized: "Deleted \(outcome.deleted.count) of \(outcome.deleted.count + outcome.failed.count). Delete the rest in the Files app — Calc isn’t allowed to modify where they’re stored.")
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

    func refreshAfterEdit(of item: VaultItem, outcome: ImageEditView.SaveOutcome) async {
        if outcome == .overwritten {
            thumbnailCache[item.id] = nil
        }
        await refresh()
        switch outcome {
        case .overwritten:
            notice = String(localized: "Photo updated.")
        case .savedAsNew:
            notice = String(localized: "Saved as a new photo.")
        }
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
        for item in items where item.mediaType == .video && item.durationSeconds == nil {
            backfillVideoDurationIfNeeded(item, generation: generation)
        }
    }

    private func backfillVideoDurationIfNeeded(_ item: VaultItem, generation: Int) {
        guard item.mediaType == .video, item.durationSeconds == nil else { return }
        guard !durationBackfillIDs.contains(item.id) else { return }
        durationBackfillIDs.insert(item.id)
        Task {
            defer { durationBackfillIDs.remove(item.id) }
            guard let seconds = try? await store.resolveVideoDuration(for: item) else { return }
            guard generation == stateGeneration else { return }
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].durationSeconds = seconds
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
            notice = String(localized: "Deletion cancelled. Originals were kept.")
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
            notice = item.isFavorite ? String(localized: "Removed from Favourites.") : String(localized: "Added to Favourites.")
            Haptics.keyTap()
        } catch {
            errorText = error.localizedDescription
        }
    }

    func toggleThumbnailBlurred(_ item: VaultItem) async {
        guard item.mediaType.supportsThumbnailBlur else { return }
        do {
            let blurred = !item.isThumbnailBlurred
            try await store.setThumbnailBlurred(id: item.id, blurred)
            await refresh()
            notice = blurred
                ? String(localized: "Thumbnail blurred.")
                : String(localized: "Thumbnail shown.")
            Haptics.keyTap()
        } catch {
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    func setThumbnailBlurred(_ items: [VaultItem], _ isBlurred: Bool) async {
        let eligible = items.filter(\.mediaType.supportsThumbnailBlur)
        guard !eligible.isEmpty else { return }
        let generation = stateGeneration
        isLoading = true
        defer { isLoading = false }
        do {
            try Task.checkCancellation()
            try await store.setThumbnailBlurred(ids: Set(eligible.map(\.id)), isBlurred)
            guard generation == stateGeneration else { return }
            await refresh()
            notice = isBlurred
                ? String(localized: "Thumbnail blurred.")
                : String(localized: "Thumbnail shown.")
            Haptics.success()
        } catch is CancellationError {
            return
        } catch {
            guard generation == stateGeneration else { return }
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    func toggleHiddenFromLibrary(_ item: VaultItem) async {
        do {
            let hidden = !item.isHiddenFromLibrary
            try await store.setHiddenFromLibrary(id: item.id, hidden)
            await refresh()
            notice = hidden
                ? String(localized: "Hidden from All and Favourites.")
                : String(localized: "Shown in All and Favourites.")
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
                notice = String(localized: "Moved to \(folder.name).")
            } else {
                notice = String(localized: "Removed from folder.")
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
            if let folderID, let folder = folder(withID: folderID) {
                notice = String(localized: "Moved \(items.count) items to \(folder.name).")
            } else {
                notice = String(localized: "Removed \(items.count) items from their folders.")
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
            notice = isFavourite
                ? String(localized: "Added \(items.count) items to Favourites.")
                : String(localized: "Removed \(items.count) items from Favourites.")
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
            notice = isHidden
                ? String(localized: "Hidden \(items.count) items from All and Favourites.")
                : String(localized: "Shown \(items.count) items in All and Favourites.")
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
            notice = String(localized: "Deleted \(items.count) items from Memory.")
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
                notice = String(localized: "Renamed.")
            case .folder(let folder):
                try await store.renameFolder(id: folder.id, name: trimmed)
                notice = String(localized: "Folder renamed.")
            case .newFolder(let parentID):
                let folder = try await store.createFolder(name: trimmed, parentID: parentID)
                libraryFilter = .folder(folder.id)
                notice = String(localized: "Folder created.")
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
                notice = String(localized: "Operation partially completed: \(processed) of \(affected.count) items processed. Try again for the remaining items.")
            } else {
                errorText = error.localizedDescription
            }
            Haptics.error()
        }
    }

    private func deletionNotice(for disposition: FolderItemDisposition, count: Int) -> String {
        switch disposition {
        case .unfile:
            return count == 0
                ? String(localized: "Folder deleted.")
                : String(localized: "Folder deleted. \(count) items kept in Memory.")
        case .moveTo(let destination):
            if let destination, let folder = folder(withID: destination) {
                return String(localized: "Folder deleted. \(count) items moved to \(folder.name).")
            }
            return String(localized: "Folder deleted. \(count) items kept in Memory.")
        case .restoreToPhotos:
            return String(localized: "Folder deleted. \(count) items restored to Photos.")
        case .deleteItems:
            return String(localized: "Folder and \(count) items deleted.")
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
            kind: .restored,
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
            kind: .saved,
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

    private enum BulkExportKind {
        case restored
        case saved
    }

    private func reportBulkExport(
        completed: Int,
        total: Int,
        kind: BulkExportKind,
        lastError: Error?
    ) {
        if completed == total {
            switch kind {
            case .restored:
                notice = String(localized: "\(completed) items restored to Photos and removed from Memory.")
            case .saved:
                notice = String(localized: "\(completed) items saved to Photos.")
            }
        } else if completed > 0 {
            switch kind {
            case .restored:
                notice = String(localized: "\(completed) of \(total) items restored to Photos and removed from Memory. The remaining items could not be processed.")
            case .saved:
                notice = String(localized: "\(completed) of \(total) items saved to Photos. The remaining items could not be processed.")
            }
        } else if let lastError {
            errorText = lastError.localizedDescription
        } else {
            notice = String(localized: "Operation cancelled.")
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
                notice = String(localized: "Copied. Clipboard clears in \(Self.formatTTL(seconds)).")
            } else {
                notice = String(localized: "Copied to clipboard.")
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
