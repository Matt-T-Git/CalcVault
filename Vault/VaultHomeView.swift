import SwiftUI
import PhotosUI

struct VaultHomeView: View {
    private enum Section: String, CaseIterable {
        case photos = "Photos"
        case videos = "Videos"

        var mediaType: VaultMediaType {
            switch self {
            case .photos: .image
            case .videos: .video
            }
        }

        var emptyIcon: String {
            switch self {
            case .photos: "photo.on.rectangle.angled"
            case .videos: "video"
            }
        }
    }

    private struct SlideshowPresentation: Identifiable {
        let id = UUID()
        let items: [VaultItem]
        let mode: VaultSlideshowView.Mode
    }

    @Environment(AppSession.self) private var session
    @State private var model = VaultViewModel()
    @State private var selectedSection: Section = .photos
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPicker = false
    @State private var showSettings = false
    @State private var pickerFlowActive = false
    @State private var slideshow: SlideshowPresentation?

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        NavigationStack {
            ZStack {
                CalcTheme.vaultBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    Picker("Media", selection: $selectedSection) {
                        ForEach(Section.allCases, id: \.self) { section in
                            Text(section.rawValue)
                                .tag(section)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    if displayedItems.isEmpty && !model.isLoading {
                        emptyState
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(displayedItems) { item in
                                    Button {
                                        model.selectedItem = item
                                    } label: {
                                        VaultCell(item: item, image: model.thumbnailCache[item.id])
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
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
                                }
                            }
                            .padding(16)
                        }
                    }
                }

                if model.isLoading {
                    ProgressView()
                        .tint(CalcTheme.vaultAccent)
                        .scaleEffect(1.2)
                        .padding(24)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }

                if let notice = session.statusMessage {
                    noticeBanner(notice) { session.statusMessage = nil }
                } else if let notice = model.notice {
                    noticeBanner(notice) { model.notice = nil }
                }
            }
            .navigationTitle("Memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        session.lockNow()
                    } label: {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(CalcTheme.vaultSecondary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        Button {
                            startSlideshow()
                        } label: {
                            Image(systemName: "play.rectangle.fill")
                                .foregroundStyle(displayedItems.isEmpty ? CalcTheme.vaultSecondary.opacity(0.45) : CalcTheme.vaultAccent)
                        }
                        .disabled(displayedItems.isEmpty)
                        .accessibilityLabel("Start \(selectedSection.rawValue) slideshow")

                        Button {
                            Task {
                                beginPickerFlow()
                                await model.ensureLibraryAccess()
                                showPicker = true
                            }
                        } label: {
                            Image(systemName: "plus")
                                .fontWeight(.semibold)
                                .foregroundStyle(CalcTheme.vaultAccent)
                        }
                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                                .foregroundStyle(CalcTheme.vaultSecondary)
                        }
                    }
                }
            }
            .toolbarBackground(CalcTheme.vaultBackground, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        // `photoLibrary: .shared()` is required for PhotosPickerItem.itemIdentifier to be
        // populated; without it we cannot offer to delete the originals.
        .photosPicker(
            isPresented: $showPicker,
            selection: $pickerItems,
            maxSelectionCount: 20,
            matching: .any(of: [.images, .videos]),
            photoLibrary: .shared()
        )
        .task { await model.refresh() }
        .onChange(of: selectedSection) { _, _ in
            Task {
                await model.loadThumbnails(for: displayedItems)
            }
        }
        .onChange(of: showPicker) { _, isShowing in
            // Cancelled without picking anything; otherwise the import path ends the flow.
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
        .sheet(item: $model.selectedItem) { item in
            MediaViewer(item: item) {
                await model.refreshAfterEdit(of: item)
            }
        }
        .sheet(item: $model.infoItem) { item in
            ImageInfoView(item: item)
        }
        .fullScreenCover(item: $model.editItem) { item in
            ImageEditView(item: item) {
                await model.refreshAfterEdit(of: item)
            }
        }
        .fullScreenCover(item: $slideshow) { presentation in
            VaultSlideshowView(items: presentation.items, mode: presentation.mode)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .alert("Remove from Photos?", isPresented: $model.showDeleteOriginals) {
            Button("Keep Originals", role: .cancel) {
                Task { await model.clearPendingSourceIDs() }
            }
            Button("Delete Originals", role: .destructive) {
                Task { await model.deleteOriginals() }
            }
        } message: {
            Text("Imported items are stored in encrypted memory. \n\nYou can remove the originals from the Photos library. iOS will ask you to confirm.")
        }
        .alert("Empty Recently Deleted", isPresented: $model.showRecentlyDeletedReminder) {
            Button("Got It", role: .cancel) {}
        } message: {
            Text("Photos moved the originals to Recently Deleted. \n\nOpen the Photos app, go to Utilities → Recently Deleted, and delete them there too if you want them gone permanently.")
        }
        .overlay {
            if model.pendingVaultDeleteItem != nil {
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
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .animation(CalcTheme.spring, value: model.pendingVaultDeleteItem?.id)
        .alert("Error", isPresented: Binding(
            get: { model.errorText != nil },
            set: { if !$0 { model.errorText = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorText = nil }
        } message: {
            Text(model.errorText ?? "")
        }
    }

    /// Suppresses auto-lock for the whole pick-and-import round trip, which bounces the
    /// scene through .inactive (and sometimes .background) without the user leaving.
    private func beginPickerFlow() {
        guard !pickerFlowActive else { return }
        pickerFlowActive = true
        session.beginSystemInteraction()
    }

    private func endPickerFlow() {
        guard pickerFlowActive else { return }
        pickerFlowActive = false
        session.endSystemInteraction()
    }

    private var displayedItems: [VaultItem] {
        model.items.filter { $0.mediaType == selectedSection.mediaType }
    }

    private func startSlideshow() {
        guard !displayedItems.isEmpty else { return }
        slideshow = SlideshowPresentation(
            items: displayedItems,
            mode: selectedSection == .photos ? .photos : .videos
        )
    }

    private func noticeBanner(_ text: String, dismiss: @escaping () -> Void) -> some View {
        VStack {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(CalcTheme.vaultAccent)
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                Button {
                    withAnimation(CalcTheme.spring) { dismiss() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption)
                        .foregroundStyle(CalcTheme.vaultSecondary)
                }
            }
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16)

            Spacer()
        }
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: selectedSection.emptyIcon)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(CalcTheme.vaultAccent)
            Text("No \(selectedSection.rawValue.lowercased()) yet")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text("Imported \(selectedSection.rawValue.lowercased()) appear here automatically.")
                .font(.system(size: 15, design: .rounded))
                .foregroundStyle(CalcTheme.vaultSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct VaultCell: View {
    let item: VaultItem
    let image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(CalcTheme.vaultCard)

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: item.mediaType == .video ? "video" : "photo")
                    .font(.title2)
                    .foregroundStyle(CalcTheme.vaultSecondary)
            }

            if item.mediaType == .video {
                VStack {
                    Spacer()
                    HStack {
                        Image(systemName: "play.fill")
                            .font(.caption2)
                        Spacer()
                    }
                    .padding(8)
                    .foregroundStyle(.white)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .top, endPoint: .bottom))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
