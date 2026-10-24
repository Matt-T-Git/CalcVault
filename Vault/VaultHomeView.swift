import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// Pure selection rules kept separate from view state so mixed selections are predictable and
/// regression-testable.
struct VaultSelectionCapabilities {
    let items: [VaultItem]

    var allFavourite: Bool {
        !items.isEmpty && items.allSatisfy(\.isFavorite)
    }

    var allHidden: Bool {
        !items.isEmpty && items.allSatisfy(\.isHiddenFromLibrary)
    }

    var canHide: Bool {
        !items.isEmpty && items.allSatisfy { $0.folderID != nil }
    }

    var supportsPhotos: Bool {
        !items.isEmpty && items.allSatisfy(\.mediaType.supportsPhotos)
    }

    var canBlurThumbnail: Bool {
        items.contains { $0.mediaType.supportsThumbnailBlur }
    }

    var allEligibleThumbnailsBlurred: Bool {
        let eligible = items.filter(\.mediaType.supportsThumbnailBlur)
        return !eligible.isEmpty && eligible.allSatisfy(\.isThumbnailBlurred)
    }

    var sharesFolder: Bool {
        guard let first = items.first else { return false }
        return items.allSatisfy { $0.folderID == first.folderID }
    }

    var commonFolderID: UUID? {
        sharesFolder ? items.first?.folderID : nil
    }
}

struct VaultHomeView: View {
    private enum Section: String, CaseIterable {
        case all = "All"
        case photos = "Photos"
        case videos = "Videos"
        case audio = "Audio"
        case files = "Files"

        var mediaType: VaultMediaType? {
            switch self {
            case .all: nil
            case .photos: .image
            case .videos: .video
            case .audio: .audio
            case .files: .file
            }
        }

        var emptyIcon: String {
            switch self {
            case .all: "square.grid.2x2"
            case .photos: "photo.on.rectangle.angled"
            case .videos: "video"
            case .audio: "waveform"
            case .files: "doc"
            }
        }
    }

    private struct SlideshowPresentation: Identifiable {
        let id = UUID()
        let items: [VaultItem]
        let mode: VaultSlideshowView.Mode
        let startIndex: Int
    }

    private struct CollagePresentation: Identifiable {
        let id = UUID()
        let items: [VaultItem]
    }

    private enum BulkConfirmation: Identifiable {
        case share([VaultItem])
        case saveToPhotos([VaultItem])
        case restoreToPhotos([VaultItem])
        case delete([VaultItem])

        var id: String {
            switch self {
            case .share: "bulk-share"
            case .saveToPhotos: "bulk-save"
            case .restoreToPhotos: "bulk-restore"
            case .delete: "bulk-delete"
            }
        }

        var items: [VaultItem] {
            switch self {
            case .share(let items), .saveToPhotos(let items),
                 .restoreToPhotos(let items), .delete(let items):
                items
            }
        }
    }

    @Environment(AppSession.self) private var session
    @Environment(VaultTipGuide.self) private var tipGuide
    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .callout) private var vaultTabHeight = 44
    @ScaledMetric(relativeTo: .title3) private var chromeButtonSize = 52

    private var chromeButtonLength: CGFloat { min(chromeButtonSize, 52) }
    private var chipMinHeight: CGFloat { min(vaultTabHeight, 52) }
    private let store: VaultStore
    @State private var model: VaultViewModel
    @State private var selectedSection: Section = .all
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPicker = false
    @State private var showFileImporter = false
    @State private var showCamera = false
    @State private var showLinkImport = false
    @State private var showPasswords = false
    @State private var showBrowser = false
    @State private var showSlideshowChoice = false
    @State private var showSettings = false
    @State private var pickerFlowActive = false
    @State private var slideshow: SlideshowPresentation?
    @State private var collage: CollagePresentation?
    @State private var renameText = ""
    @State private var folderPendingDelete: VaultFolder?
    @State private var folderDeletePlan: FolderDeletePlan?
    @State private var folderAwaitingDestination: VaultFolder?
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var showBulkMove = false
    @State private var bulkConfirmation: BulkConfirmation?
    @State private var bulkActionRunning = false
    @State private var bulkActionTask: Task<Void, Never>?

    /// A chosen disposition awaiting final confirmation, for the two that can't be undone.
    private struct FolderDeletePlan: Identifiable {
        let id = UUID()
        let folder: VaultFolder
        let disposition: VaultViewModel.FolderItemDisposition
        let count: Int
    }

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    init(store: VaultStore = .shared, paths: VaultPaths = VaultPaths()) {
        self.store = store
        _model = State(initialValue: VaultViewModel(store: store, paths: paths))
    }

    var body: some View {
        navigationRoot
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelecting {
                bulkActionBar
            }
        }
        .accessibilityHidden(activeDialogID != "none")
        .photosPicker(
            isPresented: $showPicker,
            selection: $pickerItems,
            maxSelectionCount: 40,
            matching: .any(of: [.images, .videos]),
            photoLibrary: .shared()
        )
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.data],
            allowsMultipleSelection: true
        ) { result in
            handleFileImportResult(result)
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCaptureView(
                onCapture: handleCameraCapture,
                onCancel: {
                    showCamera = false
                    endPickerFlow()
                }
            )
            .ignoresSafeArea()
        }
        .onAppear {
            session.refreshBiometricAvailability()
        }
        .task {
            session.presentVaultIntroIfNeeded()
            await model.refresh()
            promoteVaultTips()
        }
        .task(id: homeTipAdvanceID) {
            await runHomeTipAutoAdvance()
        }
        .onChange(of: selectedSection) { _, _ in
            tipGuide.completeHomeStep(.tabs)
            endSelection()
            Task { await model.loadThumbnails(for: displayedItems) }
            promoteVaultTips()
        }
        .onChange(of: model.libraryFilter) { _, _ in
            endSelection()
            Task { await model.loadThumbnails(for: displayedItems) }
            promoteVaultTips()
        }
        .onChange(of: model.items.count) { _, _ in
            promoteVaultTips()
        }
        .onChange(of: session.hasCompletedVaultIntro) { _, _ in
            promoteVaultTips()
        }
        .onChange(of: model.errorText) { _, error in
            if let error {
                CalcAccessibility.announce("Error: \(error)")
            }
        }
        .onChange(of: model.notice) { _, notice in
            if let notice {
                CalcAccessibility.announce(notice)
            }
        }
        .onChange(of: showPicker) { _, isShowing in
            if !isShowing, pickerItems.isEmpty {
                endPickerFlow()
            }
        }
        .onChange(of: pickerItems) { _, newValue in
            guard !newValue.isEmpty else { return }
            Task {
                await model.importPickerItems(newValue)
                pickerItems = []
                endPickerFlow()
            }
        }
        .fullScreenCover(item: $model.selectedItem, content: mediaViewer)
        .onChange(of: VaultPictureInPictureController.shared.wantsInlineRestore) { _, wants in
            guard wants else { return }
            let controller = VaultPictureInPictureController.shared
            controller.wantsInlineRestore = false
            guard let id = controller.browsingItemID,
                  let item = model.items.first(where: { $0.id == id }) else { return }
            // The Picture in Picture window animates into the viewer. The viewer should
            // already be in place when that happens, not sliding up underneath it.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                model.selectedItem = item
            }
        }
        .sheet(item: $model.infoItem, content: infoSheet)
        .sheet(item: $model.pendingMoveItem, content: moveItemSheet)
        .sheet(item: $folderAwaitingDestination, content: moveFolderSheet)
        .sheet(isPresented: $showBulkMove) {
            bulkMoveSheet
        }
        .sheet(isPresented: sharePresentationBinding) {
            sharePresentation
        }
        .fullScreenCover(item: $model.editItem, content: editSheet)
        .fullScreenCover(item: $slideshow, content: slideshowView)
        .fullScreenCover(item: $collage) { presentation in
            VaultCollageView(items: presentation.items, store: store, paths: session.activePaths)
        }
        .sheet(isPresented: $showLinkImport) {
            LinkImportSheet { file in
                try await model.importPreparedFile(file)
            }
        }
        .sheet(isPresented: $showPasswords) {
            PasswordListView(store: store)
                .onDisappear {
                    Task { await model.refresh() }
                }
        }
        .fullScreenCover(isPresented: $showBrowser) {
            PrivateBrowserView(store: store, folderID: model.currentFolderID) {
                await model.refresh()
            }
        }
        .confirmationDialog("Play photos", isPresented: $showSlideshowChoice, titleVisibility: .visible) {
            Button("Slideshow") { startSlideshow(from: nil) }
            if !collageItems.isEmpty {
                Button("Collage") { startCollage() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Slideshow plays one photo at a time. Collage shows four at a time.")
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(form: SettingsFormState(session: session))
        }
        .onChange(of: showSettings) { _, presented in
            if presented {
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard showSettings else { return }
                    tipGuide.noteSettingsOpened(includeDecoy: session.activeVaultKind == .primary)
                }
            } else {
                tipGuide.noteSettingsClosed()
            }
        }
        .fullScreenCover(isPresented: vaultIntroPresentation) {
            VaultIntroView {
                session.completeVaultIntro()
            }
        }
        .overlay { dialogOverlay }
        .animation(reduceMotion ? nil : CalcTheme.spring, value: activeDialogID)
        .onReceive(NotificationCenter.default.publisher(for: .vaultDidLock)) { _ in
            bulkActionTask?.cancel()
            bulkActionTask = nil
            model.prepareForLock()
            pickerItems = []
            showPicker = false
            showFileImporter = false
            showCamera = false
            showLinkImport = false
            showPasswords = false
            showBrowser = false
            showSlideshowChoice = false
            showSettings = false
            slideshow = nil
            collage = nil
            session.dismissVaultIntroWithoutCompleting()
            endSelection()
            bulkConfirmation = nil
            showBulkMove = false
            bulkActionRunning = false
        }
    }

    private var navigationRoot: some View {
        NavigationStack {
            vaultContent
                .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Chips

    private var folderChipBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip("All", selected: model.libraryFilter == .all) {
                        model.libraryFilter = .all
                    }
                    filterChip(
                        "Favourites",
                        selected: model.libraryFilter == .favourites,
                        systemImage: "star.fill",
                        identifier: CalcAccessibilityID.vaultFavourites
                    ) {
                        tipGuide.completeHomeStep(.favourites)
                        model.libraryFilter = .favourites
                    }
                    .vaultPopoverTip(
                        VaultTipCoordinator.favouritesTip,
                        enabled: showsHomeTip(.favourites)
                    ) {
                        tipGuide.completeHomeStep(.favourites)
                    }
                    ForEach(model.rootFolders) { folder in
                        filterChip(folder.name, selected: isSelected(folder), systemImage: "folder.fill") {
                            model.libraryFilter = .folder(folder.id)
                        }
                        .accessibilityAction(named: "Rename") {
                            beginRename(.folder(folder))
                        }
                        .accessibilityAction(named: "New Subfolder") {
                            beginRename(.newFolder(parentID: folder.id))
                        }
                        .accessibilityAction(named: "Delete Folder") {
                            folderPendingDelete = folder
                        }
                        .contextMenu {
                            Button {
                                beginRename(.folder(folder))
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            Button {
                                beginRename(.newFolder(parentID: folder.id))
                            } label: {
                                Label("New Subfolder", systemImage: "folder.badge.plus")
                            }
                            Button(role: .destructive) {
                                folderPendingDelete = folder
                            } label: {
                                Label("Delete Folder", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }

            if let rootID = selectedRootForSubchips {
                let children = model.subfolders(of: rootID)
                if !children.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(children) { child in
                                filterChip(child.name, selected: isSelected(child), systemImage: "folder") {
                                    model.libraryFilter = .folder(child.id)
                                }
                                .accessibilityAction(named: "Rename") {
                                    beginRename(.folder(child))
                                }
                                .accessibilityAction(named: "Delete Folder") {
                                    folderPendingDelete = child
                                }
                                .contextMenu {
                                    Button {
                                        beginRename(.folder(child))
                                    } label: {
                                        Label("Rename", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        folderPendingDelete = child
                                    } label: {
                                        Label("Delete Folder", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
        }
        .padding(.bottom, 10)
        .dynamicTypeSize(.xSmall ... .xxxLarge)
    }

    /// When a root or one of its children is selected, expose that root for the subchip row.
    private var selectedRootForSubchips: UUID? {
        guard case .folder(let id) = model.libraryFilter,
              let folder = model.folder(withID: id) else { return nil }
        return folder.parentID ?? folder.id
    }

    private func isSelected(_ folder: VaultFolder) -> Bool {
        if case .folder(let id) = model.libraryFilter { return id == folder.id }
        return false
    }

    private func filterChip(
        _ title: String,
        selected: Bool,
        systemImage: String? = nil,
        identifier: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if selected && differentiateWithoutColor {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                }
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.callout.weight(.semibold))
            }
            .foregroundStyle(selected ? theme.accentForeground : theme.primaryText)
            .padding(.horizontal, 14)
            .frame(minHeight: chipMinHeight)
            .background(
                Capsule().fill(selected ? theme.vaultAccent : theme.vaultCard)
            )
            .overlay {
                if selected && differentiateWithoutColor {
                    Capsule().stroke(.black, lineWidth: 2)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(selected ? "Selected" : "Not selected")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        .modifier(OptionalAccessibilityIdentifier(identifier: identifier))
    }

    // MARK: - Context menu

    @ViewBuilder
    private func itemContextMenu(_ item: VaultItem) -> some View {
        Button {
            Task { await model.toggleFavorite(item) }
        } label: {
            Label(
                item.isFavorite ? "Unfavourite" : "Favourite",
                systemImage: item.isFavorite ? "star.slash" : "star"
            )
        }
        Button {
            beginRename(.item(item))
        } label: {
            Label("Rename", systemImage: "pencil")
        }
        Button {
            model.pendingMoveItem = item
        } label: {
            Label("Move to…", systemImage: "folder")
        }
        if item.folderID != nil {
            Button {
                Task { await model.toggleHiddenFromLibrary(item) }
            } label: {
                Label(
                    item.isHiddenFromLibrary ? "Show in All" : "Hide from All",
                    systemImage: item.isHiddenFromLibrary ? "eye" : "eye.slash"
                )
            }
        }
        if item.mediaType.supportsThumbnailBlur {
            Button {
                Task { await model.toggleThumbnailBlurred(item) }
            } label: {
                Label(
                    item.isThumbnailBlurred ? "Show Thumbnail" : "Blur Thumbnail",
                    systemImage: item.isThumbnailBlurred ? "photo" : "camera.filters"
                )
            }
        }
        if item.mediaType != .file {
            Button {
                startSlideshow(from: item)
            } label: {
                Label("Start Slideshow", systemImage: "play.rectangle")
            }
        }
        Divider()
        Button {
            model.exportWarning = .share(item)
        } label: {
            Label("Share…", systemImage: "square.and.arrow.up")
        }
        if item.mediaType.supportsPhotos {
            Button {
                model.exportWarning = .saveToPhotos(item)
            } label: {
                Label("Save to Photos", systemImage: "square.and.arrow.down")
            }
            Button {
                model.exportWarning = .restoreToPhotos(item)
            } label: {
                Label("Restore to Photos", systemImage: "arrow.uturn.backward")
            }
        }
        if item.mediaType == .image {
            Button {
                Task { await model.copyImageToPasteboard(item) }
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
        }
        Divider()
        Button {
            model.infoItem = item
        } label: {
            Label("Info", systemImage: "info.circle")
        }
        if item.mediaType == .image {
            Button {
                model.editItem = item
            } label: {
                Label("Edit", systemImage: "crop.rotate")
            }
        }
        Button(role: .destructive) {
            model.confirmVaultDelete(item)
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: - Dialogs

    private var activeDialogID: String {
        if let confirmation = bulkConfirmation { return confirmation.id }
        if model.pendingVaultDeleteItem != nil { return "delete-item" }
        if model.showDeleteOriginals { return "delete-originals" }
        if model.showRecentlyDeletedReminder { return "recently-deleted" }
        if model.showDeleteImportedFiles { return "delete-imported-files" }
        if model.showFilesRecentlyDeletedReminder { return "files-recently-deleted" }
        if model.exportWarning != nil { return "export" }
        if model.renameTarget != nil { return "rename" }
        if folderPendingDelete != nil { return "delete-folder" }
        if let plan = folderDeletePlan { return "delete-folder-plan-\(plan.id)" }
        if let error = model.errorText { return "error-\(error)" }
        return "none"
    }

    @ViewBuilder
    private var dialogOverlay: some View {
        if let confirmation = bulkConfirmation {
            bulkConfirmationDialog(confirmation)
                .transition(.themedDialog)
        } else if model.pendingVaultDeleteItem != nil {
            ConfirmDialog(
                title: "Delete from Memory?",
                confirmTitle: "Delete",
                message: {
                    VStack(spacing: 14) {
                        Text("This permanently removes the encrypted item from Calc.")
                        Text("This cannot be undone.")
                            .fontWeight(.bold)
                            .foregroundStyle(.red)
                    }
                },
                onCancel: { model.pendingVaultDeleteItem = nil },
                onConfirm: { Task { await model.performPendingVaultDelete() } }
            )
            .transition(.themedDialog)
        } else if model.showDeleteOriginals {
            ConfirmDialog(
                title: "Remove from Photos?",
                confirmTitle: "Delete Originals",
                cancelTitle: "Keep Originals",
                message: {
                    VStack(spacing: 14) {
                        Text("Imported items are stored in encrypted memory.")
                        Text("You can remove the originals from the Photos library. iOS will ask you to confirm.")
                    }
                },
                onCancel: {
                    model.showDeleteOriginals = false
                    Task { await model.clearPendingSourceIDs() }
                },
                onConfirm: {
                    model.showDeleteOriginals = false
                    session.beginSystemInteraction()
                    Task {
                        await model.deleteOriginals()
                        session.endSystemInteraction()
                    }
                }
            )
            .transition(.themedDialog)
        } else if model.showRecentlyDeletedReminder {
            ConfirmDialog(
                title: "Empty Recently Deleted",
                confirmTitle: "Got It",
                cancelTitle: nil,
                isDestructive: false,
                message: {
                    VStack(spacing: 14) {
                        Text("Photos moved the originals to Recently Deleted.")
                        Text("Open the Photos app, go to Utilities → Recently Deleted, and delete them there too if you want them gone permanently.")
                    }
                },
                onConfirm: { model.showRecentlyDeletedReminder = false }
            )
            .transition(.themedDialog)
        } else if model.showDeleteImportedFiles {
            ConfirmDialog(
                title: "Remove from Files?",
                confirmTitle: "Delete Originals",
                cancelTitle: "Keep Originals",
                message: {
                    VStack(spacing: 14) {
                        Text("Imported files are stored in encrypted memory.")
                        Text("You can delete the originals from the Files app. Anything Calc isn’t allowed to modify has to be deleted there yourself.")
                    }
                },
                onCancel: { model.keepImportedOriginals() },
                onConfirm: { Task { await model.deleteImportedOriginals() } }
            )
            .transition(.themedDialog)
        } else if model.showFilesRecentlyDeletedReminder {
            ConfirmDialog(
                title: "Empty Recently Deleted",
                confirmTitle: "Got It",
                cancelTitle: nil,
                isDestructive: false,
                message: {
                    VStack(spacing: 14) {
                        Text("Files keeps deleted originals in Recently Deleted for up to 30 days.")
                        Text("Open the Files app, go to Browse → Recently Deleted, and delete them there too if you want them gone permanently.")
                    }
                },
                onConfirm: { model.showFilesRecentlyDeletedReminder = false }
            )
            .transition(.themedDialog)
        } else if let warning = model.exportWarning {
            ConfirmDialog(
                title: warning.title,
                confirmTitle: warning.confirmTitle,
                isDestructive: warning.removesFromVault,
                message: {
                    VStack(spacing: 14) {
                        if warning.removesFromVault {
                            Text("This puts the file back in the Photos library, where it is no longer protected by Calc’s encryption.")
                            Text("The encrypted copy is deleted from Memory.")
                                .fontWeight(.bold)
                                .foregroundStyle(theme.primaryText)
                        } else {
                            Text("This decrypts a temporary copy outside Memory.")
                            Text("It will no longer be protected by Calc’s encryption.")
                                .fontWeight(.bold)
                                .foregroundStyle(theme.primaryText)
                        }
                    }
                },
                onCancel: { model.exportWarning = nil },
                onConfirm: {
                    beginPickerFlow()
                    Task {
                        await model.confirmExport()
                        if model.shareURLs.isEmpty {
                            endPickerFlow()
                        }
                    }
                }
            )
            .transition(.themedDialog)
        } else if let target = model.renameTarget {
            TextInputDialog(
                title: target.title,
                message: nil,
                confirmTitle: target.confirmTitle,
                placeholder: "Name",
                text: $renameText,
                onCancel: { model.renameTarget = nil },
                onConfirm: {
                    Task { await model.submitRename(name: renameText) }
                }
            )
            .transition(.themedDialog)
        } else if let folder = folderPendingDelete {
            folderDeleteDialog(folder)
                .transition(.themedDialog)
        } else if let plan = folderDeletePlan {
            ConfirmDialog(
                title: plan.disposition.isRestore ? "Restore \(plan.count) to Photos?" : "Delete \(plan.count) \(plan.count == 1 ? "item" : "items")?",
                confirmTitle: plan.disposition.isRestore ? "Restore" : "Delete",
                message: {
                    VStack(spacing: 14) {
                        if plan.disposition.isRestore {
                            Text("The files go back to the Photos library, where they are no longer protected by Calc’s encryption.")
                            Text("The encrypted copies are deleted from Memory.")
                                .fontWeight(.bold)
                                .foregroundStyle(theme.primaryText)
                        } else {
                            Text("This permanently removes “\(plan.folder.name)” and everything filed inside it.")
                            Text("This cannot be undone.")
                                .fontWeight(.bold)
                                .foregroundStyle(.red)
                        }
                    }
                },
                onCancel: { folderDeletePlan = nil },
                onConfirm: {
                    let confirmed = plan
                    folderDeletePlan = nil
                    Task {
                        await model.deleteFolder(confirmed.folder, disposition: confirmed.disposition)
                    }
                }
            )
            .transition(.themedDialog)
        } else if let errorText = model.errorText {
            ConfirmDialog(
                title: "Error",
                confirmTitle: "OK",
                cancelTitle: nil,
                isDestructive: false,
                message: { Text(errorText) },
                onConfirm: { model.errorText = nil }
            )
            .transition(.themedDialog)
        }
    }

    private func bulkConfirmationDialog(_ confirmation: BulkConfirmation) -> some View {
        let count = confirmation.items.count
        let noun = count == 1 ? "item" : "items"

        return ConfirmDialog(
            title: bulkConfirmationTitle(confirmation, count: count),
            confirmTitle: bulkConfirmationButtonTitle(confirmation),
            isDestructive: {
                switch confirmation {
                case .restoreToPhotos, .delete: true
                case .share, .saveToPhotos: false
                }
            }(),
            message: {
                VStack(spacing: 14) {
                    switch confirmation {
                    case .share:
                        Text(
                            count == 1
                                ? "This decrypts a temporary copy outside Memory."
                                : "This decrypts temporary copies of \(count) \(noun) outside Memory."
                        )
                        Text(
                            count == 1
                                ? "It will no longer be protected by Calc’s encryption."
                                : "They will no longer be protected by Calc’s encryption."
                        )
                            .fontWeight(.bold)
                            .foregroundStyle(theme.primaryText)
                    case .saveToPhotos:
                        Text("\(count) \(noun.capitalized) will be copied to the Photos library.")
                        Text("The encrypted copies stay in Memory.")
                    case .restoreToPhotos:
                        Text("\(count) \(noun.capitalized) will be returned to the Photos library.")
                        Text("The encrypted copies will be deleted from Memory.")
                            .fontWeight(.bold)
                            .foregroundStyle(theme.primaryText)
                    case .delete:
                        Text("This permanently removes \(count) encrypted \(noun) from Calc.")
                        Text("This cannot be undone.")
                            .fontWeight(.bold)
                            .foregroundStyle(.red)
                    }
                }
            },
            onCancel: { bulkConfirmation = nil },
            onConfirm: { confirmBulkAction(confirmation) }
        )
    }

    private func bulkConfirmationTitle(_ confirmation: BulkConfirmation, count: Int) -> String {
        switch confirmation {
        case .share: "Share \(count) \(count == 1 ? "Item" : "Items")?"
        case .saveToPhotos: "Save \(count) to Photos?"
        case .restoreToPhotos: "Restore \(count) to Photos?"
        case .delete: "Delete \(count) \(count == 1 ? "Item" : "Items")?"
        }
    }

    private func bulkConfirmationButtonTitle(_ confirmation: BulkConfirmation) -> String {
        switch confirmation {
        case .share: "Share"
        case .saveToPhotos: "Save"
        case .restoreToPhotos: "Restore"
        case .delete: "Delete"
        }
    }

    /// An empty folder just needs a yes/no. A folder holding files has to ask what happens to them.
    @ViewBuilder
    private func folderDeleteDialog(_ folder: VaultFolder) -> some View {
        let affected = model.items(in: folder)
        let hasSubfolders = folder.isRoot && !model.subfolders(of: folder.id).isEmpty

        if affected.isEmpty {
            ConfirmDialog(
                title: "Delete “\(folder.name)”?",
                confirmTitle: "Delete Folder",
                message: {
                    VStack(spacing: 14) {
                        Text("This folder is empty.")
                        if hasSubfolders {
                            Text("Its subfolders will be deleted too.")
                        }
                    }
                },
                onCancel: { folderPendingDelete = nil },
                onConfirm: {
                    let doomed = folder
                    folderPendingDelete = nil
                    Task { await model.deleteFolder(doomed) }
                }
            )
        } else {
            let count = affected.count
            let noun = count == 1 ? "item" : "items"
            OptionsDialog(
                title: "Delete “\(folder.name)”?",
                message: {
                    VStack(spacing: 8) {
                        Text("This folder holds \(count) \(noun).")
                        if hasSubfolders {
                            Text("Its subfolders will be deleted too.")
                        }
                        Text("What should happen to them?")
                    }
                },
                options: folderDeleteOptions(
                    folder: folder,
                    affected: affected,
                    noun: noun
                ),
                onCancel: { folderPendingDelete = nil }
            )
        }
    }

    private func folderDeleteOptions(
        folder: VaultFolder,
        affected: [VaultItem],
        noun: String
    ) -> [OptionsDialogOption] {
        let count = affected.count
        var options: [OptionsDialogOption] = [
            .init(
                title: "Keep in Memory",
                subtitle: "Stay encrypted, shown under All",
                systemImage: "tray"
            ) {
                folderPendingDelete = nil
                Task { await model.deleteFolder(folder, disposition: .unfile) }
            },
            .init(
                title: "Move to Another Folder…",
                subtitle: "Pick a destination",
                systemImage: "folder"
            ) {
                folderPendingDelete = nil
                folderAwaitingDestination = folder
            }
        ]

        if affected.allSatisfy(\.mediaType.supportsPhotos) {
            options.append(
                .init(
                    title: "Restore to Photos",
                    subtitle: "Return to the camera roll, then remove from Memory",
                    systemImage: "arrow.uturn.backward"
                ) {
                    folderPendingDelete = nil
                    folderDeletePlan = FolderDeletePlan(
                        folder: folder,
                        disposition: .restoreToPhotos,
                        count: count
                    )
                }
            )
        }

        options.append(
            .init(
                title: "Delete \(noun.capitalized) Too",
                subtitle: "Permanently erase all \(count)",
                systemImage: "trash",
                isDestructive: true
            ) {
                folderPendingDelete = nil
                folderDeletePlan = FolderDeletePlan(
                    folder: folder,
                    disposition: .deleteItems,
                    count: count
                )
            }
        )
        return options
    }

    // MARK: - Helpers

    private var selectedItems: [VaultItem] {
        displayedItems.filter { selectedIDs.contains($0.id) }
    }

    private var selectionTitle: String {
        let count = selectedIDs.count
        return count == 0 ? "Select Items" : "\(count) Selected"
    }

    private var allDisplayedSelected: Bool {
        !displayedItems.isEmpty && displayedItems.allSatisfy { selectedIDs.contains($0.id) }
    }

    private var allSelectedAreFavourite: Bool {
        selectionCapabilities.allFavourite
    }

    private var allSelectedAreHidden: Bool {
        selectionCapabilities.allHidden
    }

    private var selectedItemsCanHide: Bool {
        selectionCapabilities.canHide
    }

    private var selectedItemsSupportPhotos: Bool {
        selectionCapabilities.supportsPhotos
    }

    private var selectionCapabilities: VaultSelectionCapabilities {
        VaultSelectionCapabilities(items: selectedItems)
    }

    private var bulkActionBar: some View {
        HStack(spacing: 8) {
            selectionActionButton("Move", systemImage: "folder") {
                showBulkMove = true
            }
            selectionActionButton(
                allSelectedAreFavourite ? "Unfavourite" : "Favourite",
                systemImage: allSelectedAreFavourite ? "star.slash" : "star"
            ) {
                let items = selectedItems
                let shouldFavourite = !allSelectedAreFavourite
                endSelection()
                beginBulkAction {
                    await model.setFavourite(items, shouldFavourite)
                }
            }
            selectionActionButton("Share", systemImage: "square.and.arrow.up") {
                bulkConfirmation = .share(selectedItems)
            }

            Menu {
                if selectedItemsCanHide {
                    Button {
                        let items = selectedItems
                        let shouldHide = !allSelectedAreHidden
                        endSelection()
                        beginBulkAction {
                            await model.setHidden(items, shouldHide)
                        }
                    } label: {
                        Label(
                            allSelectedAreHidden ? "Show in All" : "Hide from All",
                            systemImage: allSelectedAreHidden ? "eye" : "eye.slash"
                        )
                    }
                }
                if selectionCapabilities.canBlurThumbnail {
                    Button {
                        let items = selectedItems
                        let shouldBlur = !selectionCapabilities.allEligibleThumbnailsBlurred
                        endSelection()
                        beginBulkAction {
                            await model.setThumbnailBlurred(items, shouldBlur)
                        }
                    } label: {
                        Label(
                            selectionCapabilities.allEligibleThumbnailsBlurred ? "Show Thumbnail" : "Blur Thumbnail",
                            systemImage: selectionCapabilities.allEligibleThumbnailsBlurred ? "photo" : "camera.filters"
                        )
                    }
                }
                if selectedItemsSupportPhotos {
                    Button {
                        bulkConfirmation = .saveToPhotos(selectedItems)
                    } label: {
                        Label("Save to Photos", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        bulkConfirmation = .restoreToPhotos(selectedItems)
                    } label: {
                        Label("Restore to Photos", systemImage: "arrow.uturn.backward")
                    }
                }
                Divider()
                Button(role: .destructive) {
                    bulkConfirmation = .delete(selectedItems)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                    Text("More")
                        .font(dynamicTypeSize.isAccessibilitySize ? .caption : .caption2)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("More actions")
            .disabled(selectedItems.isEmpty)
        }
        .foregroundStyle(theme.primaryText)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Divider().overlay(Color.white.opacity(0.16))
        }
        .disabled(selectedItems.isEmpty || bulkActionRunning)
    }

    private func selectionActionButton(
        _ title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.title3)
                Text(title)
                    .font(dynamicTypeSize.isAccessibilitySize ? .caption : .caption2)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(selectedItems.isEmpty)
    }

    private var bulkMoveSheet: some View {
        MoveToFolderSheet(
            folders: model.folders,
            currentFolderID: selectionCapabilities.commonFolderID,
            showsCurrentSelection: selectionCapabilities.sharesFolder,
            onSelect: { destination in
                let items = selectedItems
                endSelection()
                beginBulkAction {
                    await model.moveItems(items, to: destination)
                }
            },
            onCreateFolder: nil
        )
    }

    private func beginSelection() {
        tipGuide.completeHomeStep(.select)
        selectedIDs.removeAll()
        isSelecting = true
        CalcAccessibility.announce(selectionTitle)
    }

    private func endSelection() {
        isSelecting = false
        selectedIDs.removeAll()
    }

    private func toggleSelection(of item: VaultItem) {
        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
        Haptics.keyTap()
    }

    private func toggleSelectAll() {
        if allDisplayedSelected {
            selectedIDs.removeAll()
        } else {
            selectedIDs = Set(displayedItems.map(\.id))
        }
        Haptics.keyTap()
        CalcAccessibility.announce(selectionTitle)
    }

    private func confirmBulkAction(_ confirmation: BulkConfirmation) {
        bulkConfirmation = nil
        let items = confirmation.items

        switch confirmation {
        case .share:
            beginPickerFlow()
            endSelection()
            beginBulkAction {
                await model.prepareShare(items)
                if model.shareURLs.isEmpty {
                    endPickerFlow()
                }
            }
        case .saveToPhotos:
            beginPickerFlow()
            endSelection()
            beginBulkAction {
                await model.saveToPhotos(items)
                endPickerFlow()
            }
        case .restoreToPhotos:
            beginPickerFlow()
            endSelection()
            beginBulkAction {
                await model.restoreToPhotos(items)
                endPickerFlow()
            }
        case .delete:
            endSelection()
            beginBulkAction {
                await model.deleteItems(items)
            }
        }
    }

    private func beginBulkAction(_ operation: @escaping @MainActor () async -> Void) {
        guard !bulkActionRunning else { return }
        bulkActionRunning = true
        bulkActionTask = Task {
            await operation()
            bulkActionRunning = false
            bulkActionTask = nil
        }
    }

    private func handleCameraCapture(_ result: Result<CameraCapture, Error>) {
        showCamera = false
        switch result {
        case .success(let capture):
            Task {
                await model.importCapturedMedia(capture)
                endPickerFlow()
            }
        case .failure(let error):
            endPickerFlow()
            model.errorText = error.localizedDescription
        }
    }

    private func beginPickerFlow() {
        guard !pickerFlowActive else { return }
        pickerFlowActive = true
        session.beginSystemInteraction()
    }

    private func handleFileImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            Task {
                await model.importFileURLs(urls)
                endPickerFlow()
            }
        case .failure(let error):
            endPickerFlow()
            let nsError = error as NSError
            if nsError.code != NSUserCancelledError {
                model.errorText = error.localizedDescription
            }
        }
    }

    private func endPickerFlow() {
        guard pickerFlowActive else { return }
        pickerFlowActive = false
        session.endSystemInteraction()
    }

    private var vaultChromeBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            vaultChromeSingleRow
            if !isSelecting {
                HStack(spacing: 10) {
                    vaultPasswordsButton
                    vaultBrowserButton
                    Spacer(minLength: 8)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .background(theme.vaultBackground)
        .dynamicTypeSize(.xSmall ... .xxxLarge)
    }

    private var vaultChromeSingleRow: some View {
        HStack(spacing: 10) {
            vaultChromeLeading
            Spacer(minLength: 8)
            vaultChromeTrailing
        }
    }

    @ViewBuilder
    private var vaultChromeLeading: some View {
        if isSelecting {
            vaultLockButton(
                hint: "Locks the vault and returns to the calculator."
            )
            Button("Cancel", action: endSelection)
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.vaultAccent)
                .padding(.horizontal, 14)
                .frame(minHeight: chromeButtonLength)
                .background(Capsule().fill(theme.vaultCard))
        } else {
            vaultLockButton(
                hint: "Locks the vault and returns to the calculator. Use this as the accessible alternative to sensor panic triggers."
            )
            vaultSettingsButton
        }
    }

    @ViewBuilder
    private var vaultChromeTrailing: some View {
        if isSelecting {
            Button(allDisplayedSelected ? "Deselect All" : "Select All") {
                toggleSelectAll()
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(theme.vaultAccent)
            .padding(.horizontal, 14)
            .frame(minHeight: chromeButtonLength)
            .background(Capsule().fill(theme.vaultCard))
            .disabled(displayedItems.isEmpty)
        } else {
            vaultSelectButton
            vaultSlideshowButton
            importMenu
                .disabled(bulkActionRunning || model.isLoading)
        }
    }

    private func vaultChromeIcon(_ systemName: String, tint: Color) -> some View {
        Image(systemName: systemName)
            .font(.title3)
            .foregroundStyle(tint)
            .frame(width: chromeButtonLength, height: chromeButtonLength)
            .background(Circle().fill(theme.vaultCard))
    }

    private func vaultLockButton(hint: String) -> some View {
        Button {
            tipGuide.completeHomeStep(.lock)
            Task { await session.lockNow() }
        } label: {
            vaultChromeIcon("lock.fill", tint: theme.vaultSecondary)
        }
        .accessibilityLabel("Lock vault")
        .accessibilityHint(hint)
        .accessibilityInputLabels(["Lock", "Lock vault"])
        .accessibilityShowsLargeContentViewer {
            Label("Lock vault", systemImage: "lock.fill")
        }
        .accessibilityIdentifier(CalcAccessibilityID.vaultLock)
        .accessibilityAction(
            named: "Hide screen",
            enabled: session.tiltHideEnabled && session.tiltHideCommand != .hidden
        ) {
            session.tiltHideCommand = .hidden
        }
        .vaultPopoverTip(
            VaultTipCoordinator.lockTip,
            enabled: showsHomeTip(.lock)
        ) {
            tipGuide.completeHomeStep(.lock)
        }
    }

    private var vaultSettingsButton: some View {
        Button {
            showSettings = true
        } label: {
            vaultChromeIcon("gearshape", tint: theme.vaultSecondary)
        }
        .accessibilityLabel("Settings")
        .accessibilityShowsLargeContentViewer {
            Label("Settings", systemImage: "gearshape")
        }
        .accessibilityIdentifier(CalcAccessibilityID.vaultSettings)
        .disabled(bulkActionRunning || model.isLoading)
        .vaultPopoverTip(
            VaultTipCoordinator.settingsTip,
            enabled: showsHomeTip(.settings)
        ) {
            tipGuide.completeHomeStep(.settings)
        }
    }

    private var vaultPasswordsButton: some View {
        Button {
            showPasswords = true
        } label: {
            vaultChromeIcon("key.fill", tint: theme.vaultAccent)
        }
        .disabled(bulkActionRunning || model.isLoading)
        .accessibilityLabel("Passwords")
        .accessibilityShowsLargeContentViewer {
            Label("Passwords", systemImage: "key.fill")
        }
        .accessibilityIdentifier("vault.passwords")
    }

    private var vaultBrowserButton: some View {
        Button {
            showBrowser = true
        } label: {
            vaultChromeIcon("safari", tint: theme.vaultAccent)
        }
        .disabled(bulkActionRunning || model.isLoading)
        .accessibilityLabel("Browser")
        .accessibilityShowsLargeContentViewer {
            Label("Browser", systemImage: "safari")
        }
        .accessibilityIdentifier("vault.browser")
    }

    private var vaultSelectButton: some View {
        Button(action: beginSelection) {
            vaultChromeIcon("checkmark.circle", tint: theme.vaultAccent)
        }
        .disabled(displayedItems.isEmpty || bulkActionRunning || model.isLoading)
        .accessibilityLabel("Select")
        .accessibilityHint("Selects multiple items for group actions.")
        .accessibilityShowsLargeContentViewer {
            Label("Select", systemImage: "checkmark.circle")
        }
        .accessibilityIdentifier(CalcAccessibilityID.vaultSelect)
        .vaultPopoverTip(
            VaultTipCoordinator.selectTip,
            enabled: showsHomeTip(.select) && !displayedItems.isEmpty
        ) {
            tipGuide.completeHomeStep(.select)
        }
    }

    @ViewBuilder
    private var vaultSlideshowButton: some View {
        if selectedSection != .files {
            Button {
                if selectedSection == .audio || selectedSection == .videos {
                    startSlideshow(from: nil)
                } else {
                    showSlideshowChoice = true
                }
            } label: {
                vaultChromeIcon(
                    "play.rectangle.fill",
                    tint: slideshowItems.isEmpty
                        ? theme.vaultSecondary.opacity(0.45)
                        : theme.vaultAccent
                )
            }
            .disabled(slideshowItems.isEmpty || bulkActionRunning || model.isLoading)
            .accessibilityLabel("Start slideshow")
            .accessibilityHint(slideshowEmptyHint)
            .accessibilityInputLabels(["Slideshow", "Play"])
            .accessibilityShowsLargeContentViewer {
                Label("Start slideshow", systemImage: "play.rectangle.fill")
            }
            .accessibilityIdentifier(CalcAccessibilityID.vaultSlideshow)
            .vaultPopoverTip(
                VaultTipCoordinator.slideshowTip,
                enabled: showsHomeTip(.slideshow) && !slideshowItems.isEmpty
            ) {
                tipGuide.completeHomeStep(.slideshow)
            }
        }
    }

    private var importMenu: some View {
        Menu {
            Button {
                Task {
                    tipGuide.completeHomeStep(.add)
                    beginPickerFlow()
                    guard await model.ensureCameraAccess() else {
                        endPickerFlow()
                        return
                    }
                    showCamera = true
                }
            } label: {
                Label("Take Photo or Video", systemImage: "camera")
            }
            Button {
                Task {
                    tipGuide.completeHomeStep(.add)
                    beginPickerFlow()
                    await model.ensureLibraryAccess()
                    showPicker = true
                }
            } label: {
                Label("Import from Photos", systemImage: "photo.on.rectangle")
            }
            Button {
                tipGuide.completeHomeStep(.add)
                beginPickerFlow()
                showFileImporter = true
            } label: {
                Label("Import from Files", systemImage: "folder")
            }
            Button {
                tipGuide.completeHomeStep(.add)
                showLinkImport = true
            } label: {
                Label("Add from Link", systemImage: "link")
            }
            Button {
                tipGuide.completeHomeStep(.add)
                Task { await model.createTextDocument(markdown: false) }
            } label: {
                Label("New Text", systemImage: "doc.text")
            }
            Button {
                tipGuide.completeHomeStep(.add)
                Task { await model.createTextDocument(markdown: true) }
            } label: {
                Label("New Markdown", systemImage: "doc.richtext")
            }
            Button {
                tipGuide.completeHomeStep(.add)
                presentNewFolder()
            } label: {
                Label("New Folder", systemImage: "folder.badge.plus")
            }
            if case .folder(let id) = model.libraryFilter,
               let folder = model.folder(withID: id),
               folder.isRoot {
                Button {
                    beginRename(.newFolder(parentID: id))
                } label: {
                    Label("New Subfolder", systemImage: "folder.badge.plus")
                }
            }
        } label: {
            vaultChromeIcon("plus", tint: theme.vaultAccent)
        }
        .accessibilityLabel("Add to vault")
        .accessibilityHint("Takes a photo or video, imports from Photos, Files, or a link, creates a text file, or creates a folder.")
        .accessibilityInputLabels(["Add", "Import", "Plus"])
        .accessibilityShowsLargeContentViewer {
            Label("Add to vault", systemImage: "plus")
        }
        .accessibilityIdentifier(CalcAccessibilityID.vaultImport)
        .vaultPopoverTip(
            VaultTipCoordinator.importTip,
            enabled: showsHomeTip(.add)
        ) {
            tipGuide.completeHomeStep(.add)
        }
    }

    private var vaultContent: some View {
        ZStack {
            theme.vaultBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                vaultChromeBar
                VStack(spacing: 0) {
                    mediaPicker
                    folderChipBar
                    noticeView
                    itemsContent
                }
                .allowsHitTesting(!model.isLoading && !bulkActionRunning)
            }

            if model.isLoading {
                loadingOverlay
            }
        }
    }

    private var displayedItems: [VaultItem] {
        model.displayedItems(mediaType: selectedSection.mediaType)
    }

    /// All / Photos / Videos stay photo+video so an audio track cannot stall a photo set.
    /// The Audio tab (or starting from an audio item) uses the audio-only set.
    private var collageItems: [VaultItem] {
        displayedItems.filter { $0.mediaType == .image }
    }

    private func startCollage() {
        let photos = collageItems
        guard !photos.isEmpty else { return }
        tipGuide.completeHomeStep(.slideshow)
        collage = CollagePresentation(items: photos)
    }

    private var slideshowItems: [VaultItem] {
        if selectedSection == .audio {
            return displayedItems.filter { $0.mediaType == .audio }
        }
        return displayedItems.filter(\.mediaType.supportsPhotos)
    }

    private var slideshowEmptyHint: String {
        if slideshowItems.isEmpty {
            return selectedSection == .audio
                ? "No audio is available."
                : "No photos or videos are available."
        }
        return "Opens the slideshow."
    }

    private var vaultIntroPresentation: Binding<Bool> {
        Binding(
            get: { session.isShowingVaultIntro },
            set: { presented in
                if presented {
                    session.isShowingVaultIntro = true
                } else {
                    session.completeVaultIntro()
                }
            }
        )
    }

    private var vaultTipsEnabled: Bool {
        session.hasCompletedVaultIntro
            && !session.isShowingVaultIntro
            && !isSelecting
            && !showCamera
            && !showPicker
            && !showFileImporter
            && slideshow == nil
            && model.selectedItem == nil
            && model.infoItem == nil
            && model.editItem == nil
            && !showBulkMove
            && folderAwaitingDestination == nil
            && model.shareURLs.isEmpty
            && tipGuide.homeStep != .done
    }

    private var homeTipAdvanceID: String {
        "\(tipGuide.homeStep.rawValue)-\(vaultTipsEnabled)"
    }

    private func showsHomeTip(_ step: VaultHomeTipStep) -> Bool {
        vaultTipsEnabled && tipGuide.showsHomeTip(step)
    }

    private func promoteVaultTips() {
        guard session.hasCompletedVaultIntro else { return }
        tipGuide.updateAvailability(
            hasLibraryItems: !displayedItems.isEmpty,
            hasSlideshowItems: !slideshowItems.isEmpty,
            includeDecoy: session.activeVaultKind == .primary
        )
        tipGuide.resolveDisplayedTips()
    }

    private func runHomeTipAutoAdvance() async {
        guard vaultTipsEnabled, tipGuide.homeStep != .done else { return }
        let step = tipGuide.homeStep
        try? await Task.sleep(for: VaultTipGuide.autoAdvanceDuration)
        guard !Task.isCancelled else { return }
        tipGuide.completeHomeStep(step)
    }

    private var sharePresentationBinding: Binding<Bool> {
        Binding(
            get: { !model.shareURLs.isEmpty },
            set: { if !$0 { model.finishShare() } }
        )
    }

    @ViewBuilder
    private var sharePresentation: some View {
        if !model.shareURLs.isEmpty {
            shareSheet(urls: model.shareURLs)
        }
    }

    private var mediaPicker: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Section.allCases, id: \.self) { section in
                            filterChip(section.rawValue, selected: selectedSection == section) {
                                selectedSection = section
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            } else {
                Picker("Media", selection: $selectedSection) {
                    ForEach(Section.allCases, id: \.self) { section in
                        Text(section.rawValue)
                            .tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .frame(minHeight: chipMinHeight)
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 16)
        .dynamicTypeSize(.xSmall ... .xxxLarge)
        .accessibilityIdentifier(CalcAccessibilityID.vaultMediaTabs)
        .vaultPopoverTip(
            VaultTipCoordinator.tabsTip,
            enabled: showsHomeTip(.tabs)
        ) {
            tipGuide.completeHomeStep(.tabs)
        }
    }

    @ViewBuilder
    private var noticeView: some View {
        if let notice = session.statusMessage {
            noticeBanner(notice) { session.statusMessage = nil }
        } else if let notice = model.notice {
            noticeBanner(notice) { model.notice = nil }
        }
    }

    @ViewBuilder
    private var itemsContent: some View {
        if displayedItems.isEmpty && !model.isLoading {
            emptyState
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(displayedItems) { item in
                        vaultGridItem(item)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 16)
            }
        }
    }

    private var loadingOverlay: some View {
        ProgressView()
            .tint(theme.vaultAccent)
            .scaleEffect(1.2)
            .padding(24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Loading vault")
    }

    private func moveItemSheet(_ item: VaultItem) -> AnyView {
        AnyView(MoveToFolderSheet(
            folders: model.folders,
            currentFolderID: item.folderID,
            onSelect: { folderID in
                Task { await model.moveItem(item, to: folderID) }
            },
            onCreateFolder: {
                beginRename(.newFolder(parentID: nil))
            }
        ))
    }

    private func slideshowView(_ presentation: SlideshowPresentation) -> AnyView {
        AnyView(VaultSlideshowView(
            items: presentation.items,
            mode: presentation.mode,
            store: store,
            paths: session.activePaths,
            startIndex: presentation.startIndex
        ))
    }

    private func infoSheet(item: VaultItem) -> AnyView {
        AnyView(ImageInfoView(item: item, store: store))
    }

    private func editSheet(item: VaultItem) -> AnyView {
        AnyView(ImageEditView(item: item, store: store, onSaved: { outcome in
            await model.refreshAfterEdit(of: item, outcome: outcome)
        }))
    }

    private func shareSheet(urls: [URL]) -> some View {
        ActivityShareSheet(items: urls) {
            model.finishShare()
            endPickerFlow()
        }
    }

    private func moveFolderSheet(_ folder: VaultFolder) -> AnyView {
        let availableFolders = model.folders.filter {
            $0.id != folder.id && $0.parentID != folder.id
        }
        return AnyView(MoveToFolderSheet(
            folders: availableFolders,
            currentFolderID: nil,
            onSelect: { destination in
                Task {
                    await model.deleteFolder(folder, disposition: .moveTo(destination))
                }
            }
        ))
    }

    @ViewBuilder
    private func vaultGridItem(_ item: VaultItem) -> some View {
        if isSelecting {
            selectionGridItem(item)
        } else {
            browsingGridItem(item)
        }
    }

    private func selectionGridItem(_ item: VaultItem) -> some View {
        Button {
            toggleSelection(of: item)
        } label: {
            VaultCell(
                item: item,
                image: model.thumbnailCache[item.id],
                isSelecting: true,
                isSelected: selectedIDs.contains(item.id)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: item))
        .accessibilityValue(selectedIDs.contains(item.id) ? "Selected" : "Not selected")
        .accessibilityHint(selectedIDs.contains(item.id) ? "Double-tap to deselect." : "Double-tap to select.")
        .accessibilityAddTraits(selectedIDs.contains(item.id) ? .isSelected : [])
        .onAppear { loadThumbnailIfNeeded(for: item) }
    }

    private func browsingGridItem(_ item: VaultItem) -> some View {
        Button {
            model.selectedItem = item
        } label: {
            VaultCell(item: item, image: model.thumbnailCache[item.id])
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: item))
        .accessibilityValue(accessibilityValue(for: item))
        .accessibilityHint("Double-tap to open. Use the actions rotor for item options.")
        .accessibilityAction(
            named: item.isFavorite ? "Remove from Favourites" : "Add to Favourites"
        ) {
            Task { await model.toggleFavorite(item) }
        }
        .accessibilityAction(named: "Rename") {
            beginRename(.item(item))
        }
        .accessibilityAction(named: "Move to Folder") {
            model.pendingMoveItem = item
        }
        .accessibilityAction(named: "Share") {
            model.exportWarning = .share(item)
        }
        .accessibilityAction(named: "Edit", enabled: item.mediaType == .image) {
            model.editItem = item
        }
        .accessibilityAction(named: "Start Slideshow", enabled: item.mediaType != .file) {
            startSlideshow(from: item)
        }
        .accessibilityAction(
            named: item.isThumbnailBlurred ? "Show Thumbnail" : "Blur Thumbnail",
            enabled: item.mediaType.supportsThumbnailBlur
        ) {
            Task { await model.toggleThumbnailBlurred(item) }
        }
        .accessibilityAction(named: "Delete") {
            model.confirmVaultDelete(item)
        }
        .contextMenu { itemContextMenu(item) }
        .onAppear { loadThumbnailIfNeeded(for: item) }
    }

    private func loadThumbnailIfNeeded(for item: VaultItem) {
        guard model.thumbnailCache[item.id] == nil else { return }
        Task { await model.loadThumbnails(for: [item]) }
    }

    private func accessibilityLabel(for item: VaultItem) -> String {
        let type: String
        switch item.mediaType {
        case .image: type = "Photo"
        case .video: type = "Video"
        case .audio: type = "Audio"
        case .file: type = "File"
        case .password: type = "Password"
        }
        if item.mediaType == .video,
           let seconds = item.durationSeconds,
           seconds > 0 {
            return "\(type), \(item.displayName), \(VideoMetadataReader.formatDuration(seconds))"
        }
        return "\(type), \(item.displayName)"
    }

    private func accessibilityValue(for item: VaultItem) -> String {
        var states: [String] = []
        if item.isFavorite { states.append("Favourite") }
        if item.isHiddenFromLibrary { states.append("Hidden from All") }
        if item.isThumbnailBlurred { states.append("Thumbnail blurred") }
        return states.isEmpty ? "No additional status" : states.joined(separator: ", ")
    }

    private func mediaViewer(item: VaultItem) -> AnyView {
        AnyView(MediaViewer(
            items: displayedItems,
            startItem: item,
            store: store,
            paths: session.activePaths,
            onEdited: { editedItem, outcome in
                await model.refreshAfterEdit(of: editedItem, outcome: outcome)
            },
            onToggleFavorite: { toggledItem in
                await model.toggleFavorite(toggledItem)
            },
            onToggleHidden: { toggledItem in
                await model.toggleHiddenFromLibrary(toggledItem)
            },
            onRename: { selectedItem in
                model.selectedItem = nil
                beginRename(.item(selectedItem))
            },
            onMove: { selectedItem in
                model.selectedItem = nil
                model.pendingMoveItem = selectedItem
            },
            onShare: { selectedItem in
                model.selectedItem = nil
                model.exportWarning = .share(selectedItem)
            },
            onSaveToPhotos: { selectedItem in
                model.selectedItem = nil
                model.exportWarning = .saveToPhotos(selectedItem)
            },
            onCopy: { selectedItem in
                await model.copyImageToPasteboard(selectedItem)
            },
            onLibraryChanged: {
                await model.refresh()
            }
        ))
    }

    private func startSlideshow(from item: VaultItem?) {
        let useAudio = item?.mediaType == .audio || selectedSection == .audio
        let items = useAudio
            ? displayedItems.filter { $0.mediaType == .audio }
            : slideshowItems
        guard !items.isEmpty else { return }
        let startIndex = item.flatMap { target in items.firstIndex(where: { $0.id == target.id }) } ?? 0
        let startItem = items[startIndex]
        let mode: VaultSlideshowView.Mode
        switch startItem.mediaType {
        case .audio: mode = .audio
        case .video: mode = .videos
        case .image, .file, .password: mode = .photos
        }
        tipGuide.completeHomeStep(.slideshow)
        slideshow = SlideshowPresentation(
            items: items,
            mode: mode,
            startIndex: startIndex
        )
    }

    private func beginRename(_ target: VaultViewModel.RenameTarget) {
        renameText = target.initialName
        model.renameTarget = target
    }

    private func presentNewFolder() {
        if case .folder(let id) = model.libraryFilter,
           let folder = model.folder(withID: id),
           folder.isRoot {
            beginRename(.newFolder(parentID: id))
        } else if case .folder(let id) = model.libraryFilter,
                  let folder = model.folder(withID: id),
                  let parent = folder.parentID {
            beginRename(.newFolder(parentID: parent))
        } else {
            beginRename(.newFolder(parentID: nil))
        }
    }

    private func noticeBanner(_ text: String, dismiss: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(theme.vaultAccent)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(theme.primaryText)
            Spacer(minLength: 0)
            Button {
                withAnimation(CalcTheme.spring) { dismiss() }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundStyle(theme.vaultSecondary)
            }
            .accessibilityLabel("Dismiss notification")
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isStaticText)
        .onAppear {
            CalcAccessibility.announce(text)
        }
        .task(id: text) {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(CalcTheme.spring) { dismiss() }
        }
    }

    private var emptyState: some View {
        ViewThatFits(in: .vertical) {
            emptyStateStack
            ScrollView {
                emptyStateStack
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var emptyStateStack: some View {
        VStack(spacing: 14) {
            Image(systemName: emptyIcon)
                .font(dynamicTypeSize.isAccessibilitySize ? .title.weight(.light) : .largeTitle.weight(.light))
                .foregroundStyle(theme.vaultAccent)
                .accessibilityHidden(true)
            Text(emptyTitle)
                .font(.title2.weight(.semibold))
                .foregroundStyle(theme.primaryText)
                .multilineTextAlignment(.center)
            Text(emptySubtitle)
                .font(.body)
                .foregroundStyle(theme.vaultSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 16 : 40)
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
    }

    private var emptyIcon: String {
        switch model.libraryFilter {
        case .favourites: "star"
        case .folder: "folder"
        case .all: selectedSection.emptyIcon
        }
    }

    private var emptyTitle: String {
        switch model.libraryFilter {
        case .favourites:
            "No favourites yet"
        case .folder(let id):
            if let name = model.folder(withID: id)?.name {
                "No \(emptyNoun) in \(name)"
            } else {
                "Empty folder"
            }
        case .all:
            selectedSection == .all ? "Nothing here yet" : "No \(emptyNoun) yet"
        }
    }

    private var emptySubtitle: String {
        switch model.libraryFilter {
        case .favourites:
            "Long-press an item and choose Favourite."
        case .folder:
            "Import while this folder is selected, or use Move to…"
        case .all:
            selectedSection == .all
                ? "Imported items appear here automatically."
                : "Imported \(emptyNoun) appear here automatically."
        }
    }

    private var emptyNoun: String {
        switch selectedSection {
        case .all: "items"
        case .photos: "photos"
        case .videos: "videos"
        case .audio: String(localized: "audio files")
        case .files: "files"
        }
    }
}

struct VaultCell: View {
    let item: VaultItem
    let image: UIImage?
    var isSelecting = false
    var isSelected = false
    @Environment(\.calcTheme) private var theme

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .background(theme.vaultCard)
            .overlay {
                if let image {
                    ProtectedImageView(image: image, contentMode: .scaleAspectFill)
                        .blur(radius: item.isThumbnailBlurred ? 18 : 0, opaque: false)
                } else {
                    Image(systemName: fallbackIcon)
                        .font(.title2)
                        .foregroundStyle(theme.vaultSecondary)
                }
            }
            .overlay(alignment: .topLeading) {
                if !isSelecting,
                   item.isFavorite || item.isHiddenFromLibrary || item.isThumbnailBlurred {
                    HStack(spacing: 5) {
                        if item.isThumbnailBlurred {
                            Image(systemName: "camera.filters")
                                .accessibilityHidden(true)
                        }
                        if item.isHiddenFromLibrary {
                            Image(systemName: "eye.slash.fill")
                                .accessibilityHidden(true)
                        }
                        if item.isFavorite {
                            Image(systemName: "star.fill")
                                .accessibilityHidden(true)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(theme.vaultAccent)
                    .padding(6)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .padding(6)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2.weight(.semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(
                            isSelected ? Color.black : Color.white,
                            isSelected ? theme.vaultAccent : Color.black.opacity(0.55)
                        )
                        .padding(7)
                }
            }
            .overlay(alignment: .bottom) {
                if item.mediaType == .video {
                    HStack {
                        Image(systemName: "play.fill")
                            .font(.callout)
                        Spacer()
                        if let seconds = item.durationSeconds, seconds > 0 {
                            Text(VideoMetadataReader.formatDuration(seconds))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(8)
                    .foregroundStyle(.white)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                } else if item.mediaType == .audio {
                    HStack {
                        Image(systemName: "waveform")
                            .font(.callout)
                        Spacer()
                        if image == nil {
                            Text(item.displayName)
                                .font(.footnote.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .padding(8)
                    .foregroundStyle(.white)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                } else if item.mediaType == .file {
                    Text(item.displayName)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.75)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
            }
            .overlay {
                if isSelecting {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            isSelected ? theme.vaultAccent : theme.selectionOverlay,
                            lineWidth: isSelected ? 3 : 1
                        )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
    }

    private var fallbackIcon: String {
        switch item.mediaType {
        case .image: return "photo"
        case .video: return "video"
        case .audio: return "waveform"
        case .password: return "key.fill"
        case .file:
            guard let type = UTType(item.uti) else { return "doc.fill" }
            if type.conforms(to: .pdf) { return "doc.richtext.fill" }
            if type.conforms(to: .plainText) || type.conforms(to: .sourceCode) {
                return "doc.text.fill"
            }
            if type.conforms(to: .archive) { return "doc.zipper" }
            return "doc.fill"
        }
    }
}

private struct OptionalAccessibilityIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
