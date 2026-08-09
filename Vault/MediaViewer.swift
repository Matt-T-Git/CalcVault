import SwiftUI
import AVFoundation

struct MediaViewer: View {
    var onEdited: ((VaultItem) async -> Void)? = nil
    var onToggleFavorite: ((VaultItem) async -> Void)? = nil
    var onRename: ((VaultItem) -> Void)? = nil
    var onMove: ((VaultItem) -> Void)? = nil
    var onShare: ((VaultItem) -> Void)? = nil
    var onSaveToPhotos: ((VaultItem) -> Void)? = nil
    var onCopy: ((VaultItem) async -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var items: [VaultItem]
    @State private var currentIndex: Int
    @State private var showInfo = false
    @State private var showEdit = false
    @State private var favoriteIDs: Set<UUID>
    @State private var isImmersive = false
    @State private var reloadToken = UUID()
    @State private var activePlayer: AVPlayer?
    @State private var isVideoPlaying = false
    @State private var volume: Float = 1
    @State private var showVolume = false

    /// Restarting the auto-hide countdown is driven entirely by these flags: pausing, scrubbing,
    /// opening the volume slider or revealing the chrome all change one of them.
    private struct AutoHideKey: Hashable {
        let isImmersive: Bool
        let isVideoPlaying: Bool
        let showVolume: Bool
    }

    /// Keyed on the level too, so each adjustment restarts the slider's own countdown.
    private struct VolumeHideKey: Hashable {
        let showVolume: Bool
        let volume: Float
    }

    init(
        items: [VaultItem],
        startItem: VaultItem,
        onEdited: ((VaultItem) async -> Void)? = nil,
        onToggleFavorite: ((VaultItem) async -> Void)? = nil,
        onRename: ((VaultItem) -> Void)? = nil,
        onMove: ((VaultItem) -> Void)? = nil,
        onShare: ((VaultItem) -> Void)? = nil,
        onSaveToPhotos: ((VaultItem) -> Void)? = nil,
        onCopy: ((VaultItem) async -> Void)? = nil
    ) {
        self.onEdited = onEdited
        self.onToggleFavorite = onToggleFavorite
        self.onRename = onRename
        self.onMove = onMove
        self.onShare = onShare
        self.onSaveToPhotos = onSaveToPhotos
        self.onCopy = onCopy
        _items = State(initialValue: items)
        _currentIndex = State(
            initialValue: items.firstIndex(where: { $0.id == startItem.id }) ?? 0
        )
        _favoriteIDs = State(
            initialValue: Set(items.filter(\.isFavorite).map(\.id))
        )
    }

    private var currentItem: VaultItem {
        items[currentIndex]
    }

    private var isCurrentFavorite: Bool {
        favoriteIDs.contains(currentItem.id)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentIndex) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    MediaPageView(
                        item: item,
                        isActive: index == currentIndex,
                        reloadToken: reloadToken,
                        onTap: toggleImmersive,
                        onDismiss: { dismiss() },
                        activePlayer: $activePlayer
                    )
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
        }
        // Chrome is drawn rather than using a navigation bar: hiding a real bar changes the safe
        // area, which resized the video mid-animation. Fading overlays leaves layout untouched.
        .overlay(alignment: .top) {
            if !isImmersive {
                topBar.transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let activePlayer, !isImmersive {
                VideoPlaybackControls(
                    player: activePlayer,
                    isPlaying: $isVideoPlaying,
                    volume: $volume,
                    showVolume: $showVolume
                )
                .id(ObjectIdentifier(activePlayer))
                .padding(.bottom, 10)
                .transition(.opacity)
            }
        }
        .overlay(alignment: .trailing) {
            if showVolume, activePlayer != nil, !isImmersive {
                VerticalVolumeSlider(value: $volume, onCommit: persistVolume)
                    .padding(.trailing, 18)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .task(
            id: AutoHideKey(
                isImmersive: isImmersive,
                isVideoPlaying: isVideoPlaying,
                showVolume: showVolume
            )
        ) {
            guard !isImmersive, isVideoPlaying, !showVolume else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.45)) {
                isImmersive = true
            }
        }
        .task(id: VolumeHideKey(showVolume: showVolume, volume: volume)) {
            guard showVolume else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.3)) {
                showVolume = false
            }
        }
        .onChange(of: volume) { _, level in
            activePlayer?.volume = level
        }
        .onChange(of: activePlayer) { _, player in
            player?.volume = volume
        }
        .statusBarHidden(isImmersive)
        .persistentSystemOverlays(isImmersive ? .hidden : .automatic)
        .onAppear {
            OrientationLock.allowLandscape()
            volume = VaultConfig.load().videoVolume
        }
        .sheet(isPresented: $showInfo) {
            ImageInfoView(item: currentItem)
        }
        .fullScreenCover(isPresented: $showEdit) {
            let editedItem = currentItem
            ImageEditView(item: editedItem) {
                reloadToken = UUID()
                await onEdited?(editedItem)
            }
        }
        .onDisappear { OrientationLock.lockPortrait() }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Menu {
                Button {
                    Task { await toggleFavorite() }
                } label: {
                    Label(
                        isCurrentFavorite ? "Unfavourite" : "Favourite",
                        systemImage: isCurrentFavorite ? "star.slash" : "star"
                    )
                }
                Button { onRename?(currentItem) } label: {
                    Label("Rename", systemImage: "pencil")
                }
                Button { onMove?(currentItem) } label: {
                    Label("Move to…", systemImage: "folder")
                }
                Divider()
                Button { onShare?(currentItem) } label: {
                    Label("Share…", systemImage: "square.and.arrow.up")
                }
                Button { onSaveToPhotos?(currentItem) } label: {
                    Label("Save to Photos", systemImage: "square.and.arrow.down")
                }
                if currentItem.mediaType == .image {
                    Button {
                        let item = currentItem
                        Task { await onCopy?(item) }
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                }
                Divider()
                Button { showInfo = true } label: {
                    Label("Info", systemImage: "info.circle")
                }
                if currentItem.mediaType == .image {
                    Button { showEdit = true } label: {
                        Label("Edit", systemImage: "crop.rotate")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Item options")

            Spacer(minLength: 8)

            VStack(spacing: 1) {
                Text(currentItem.displayName)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if items.count > 1 {
                    Text("\(currentIndex + 1) of \(items.count)")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(CalcTheme.vaultSecondary)
                }
            }

            Spacer(minLength: 8)

            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 38)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private func persistVolume() {
        let level = volume
        Task {
            var config = VaultConfig.load()
            config.videoVolume = level
            try? config.save()
        }
    }

    private func toggleImmersive() {
        withAnimation(.easeInOut(duration: 0.25)) {
            isImmersive.toggle()
        }
    }

    private func toggleFavorite() async {
        let item = currentItem
        await onToggleFavorite?(item)
        if favoriteIDs.contains(item.id) {
            favoriteIDs.remove(item.id)
        } else {
            favoriteIDs.insert(item.id)
        }
        items[currentIndex].isFavorite.toggle()
    }
}
