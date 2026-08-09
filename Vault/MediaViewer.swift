import SwiftUI
import AVKit
import UniformTypeIdentifiers

struct MediaViewer: View {
    let item: VaultItem
    var onEdited: (() async -> Void)? = nil
    var onToggleFavorite: (() async -> Void)? = nil
    var onRename: (() -> Void)? = nil
    var onMove: (() -> Void)? = nil
    var onShare: (() -> Void)? = nil
    var onSaveToPhotos: (() -> Void)? = nil
    var onCopy: (() async -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var videoURL: URL?
    @State private var errorText: String?
    @State private var isLoading = true
    @State private var player: AVPlayer?
    @State private var showInfo = false
    @State private var showEdit = false
    @State private var isFavorite: Bool
    @State private var isImmersive = false

    init(
        item: VaultItem,
        onEdited: (() async -> Void)? = nil,
        onToggleFavorite: (() async -> Void)? = nil,
        onRename: (() -> Void)? = nil,
        onMove: (() -> Void)? = nil,
        onShare: (() -> Void)? = nil,
        onSaveToPhotos: (() -> Void)? = nil,
        onCopy: (() async -> Void)? = nil
    ) {
        self.item = item
        self.onEdited = onEdited
        self.onToggleFavorite = onToggleFavorite
        self.onRename = onRename
        self.onMove = onMove
        self.onShare = onShare
        self.onSaveToPhotos = onSaveToPhotos
        self.onCopy = onCopy
        _isFavorite = State(initialValue: item.isFavorite)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if isLoading {
                    ProgressView().tint(.white)
                } else if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .transition(.opacity)
                        .ignoresSafeArea(edges: isImmersive ? .all : [])
                        .contentShape(Rectangle())
                        .onTapGesture { toggleImmersive() }
                } else if let player {
                    TappableVideoPlayer(
                        player: player,
                        showsControls: !isImmersive,
                        onTap: { toggleImmersive() }
                    )
                    .ignoresSafeArea(edges: isImmersive ? .all : .bottom)
                    .onAppear { player.play() }
                } else if let errorText {
                    Text(errorText)
                        .foregroundStyle(.white)
                        .padding()
                }
            }
            .navigationTitle(item.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(isImmersive ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            Task {
                                await onToggleFavorite?()
                                isFavorite.toggle()
                            }
                        } label: {
                            Label(
                                isFavorite ? "Unfavourite" : "Favourite",
                                systemImage: isFavorite ? "star.slash" : "star"
                            )
                        }
                        Button { onRename?() } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        Button { onMove?() } label: {
                            Label("Move to…", systemImage: "folder")
                        }
                        Divider()
                        Button { onShare?() } label: {
                            Label("Share…", systemImage: "square.and.arrow.up")
                        }
                        Button { onSaveToPhotos?() } label: {
                            Label("Save to Photos", systemImage: "square.and.arrow.down")
                        }
                        if item.mediaType == .image {
                            Button {
                                Task { await onCopy?() }
                            } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                            }
                        }
                        Divider()
                        Button { showInfo = true } label: {
                            Label("Info", systemImage: "info.circle")
                        }
                        if item.mediaType == .image {
                            Button { showEdit = true } label: {
                                Label("Edit", systemImage: "crop.rotate")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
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
        .task { await load() }
        .onAppear { OrientationLock.allowLandscape() }
        .sheet(isPresented: $showInfo) {
            ImageInfoView(item: item)
        }
        .fullScreenCover(isPresented: $showEdit) {
            ImageEditView(item: item) {
                await load()
                await onEdited?()
            }
        }
        .onDisappear {
            OrientationLock.lockPortrait()
            player?.pause()
            if let videoURL {
                try? FileManager.default.removeItem(at: videoURL)
            }
        }
    }

    private func toggleImmersive() {
        withAnimation(.easeInOut(duration: 0.22)) {
            isImmersive.toggle()
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await VaultStore.shared.decryptItemData(item)
            switch item.mediaType {
            case .image:
                image = UIImage(data: data)
                if image == nil { errorText = "Could not display image." }
            case .video:
                let ext = UTType(item.uti)?.preferredFilenameExtension ?? "mov"
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(ext)
                try data.write(to: url, options: [.completeFileProtection])
                videoURL = url
                player = AVPlayer(url: url)
            case .file:
                errorText = "Preview not available for this file type."
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}
