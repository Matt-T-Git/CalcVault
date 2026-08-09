import SwiftUI
import AVKit
import UniformTypeIdentifiers

struct MediaViewer: View {
    let item: VaultItem
    var onEdited: (() async -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var videoURL: URL?
    @State private var errorText: String?
    @State private var isLoading = true
    @State private var player: AVPlayer?
    @State private var showInfo = false
    @State private var showEdit = false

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
                } else if let player {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
                        .onAppear { player.play() }
                } else if let errorText {
                    Text(errorText)
                        .foregroundStyle(.white)
                        .padding()
                }
            }
            .navigationTitle(item.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if item.mediaType == .image {
                        Menu {
                            Button {
                                showInfo = true
                            } label: {
                                Label("Info", systemImage: "info.circle")
                            }
                            Button {
                                showEdit = true
                            } label: {
                                Label("Edit", systemImage: "crop.rotate")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .task { await load() }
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
            player?.pause()
            if let videoURL {
                try? FileManager.default.removeItem(at: videoURL)
            }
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
