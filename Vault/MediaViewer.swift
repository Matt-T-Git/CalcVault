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
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                TabView(selection: $currentIndex) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        MediaPageView(
                            item: item,
                            isActive: index == currentIndex,
                            reloadToken: reloadToken,
                            onTap: toggleImmersive,
                            activePlayer: $activePlayer
                        )
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea()
            }
            .overlay(alignment: .bottom) {
                if let activePlayer, !isImmersive {
                    VideoPlaybackControls(player: activePlayer)
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(isImmersive ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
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
                        Image(systemName: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .principal) {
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
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .statusBarHidden(isImmersive)
        .persistentSystemOverlays(isImmersive ? .hidden : .automatic)
        .onAppear { OrientationLock.allowLandscape() }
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

    private func toggleImmersive() {
        withAnimation(.easeInOut(duration: 0.22)) {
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
