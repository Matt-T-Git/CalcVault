import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

/// One page of the media viewer. Each page decrypts its own item so neighbours can preload
/// while a swipe is in flight, and releases its player and temporary file when it scrolls away.
struct MediaPageView: View {
    let item: VaultItem
    let isActive: Bool
    let isImmersive: Bool
    let reloadToken: UUID
    let onTap: () -> Void

    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var videoURL: URL?
    @State private var errorText: String?
    @State private var isLoading = true

    var body: some View {
        ZStack {
            Color.black

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .transition(.opacity)
            } else if let player {
                VideoLayerView(player: player)
                    .transition(.opacity)
            } else if let errorText {
                Text(errorText)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding()
            } else if isLoading {
                ProgressView().tint(.white)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: image != nil)
        .animation(.easeInOut(duration: 0.25), value: player != nil)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .overlay(alignment: .bottom) {
            if let player, !isImmersive {
                VideoPlaybackControls(player: player)
                    .padding(.bottom, 24)
                    .transition(.opacity)
            }
        }
        .task(id: reloadToken) { await load() }
        .onChange(of: isActive) { _, active in
            guard let player else { return }
            if active {
                player.play()
            } else {
                player.pause()
            }
        }
        .onDisappear(perform: cleanUp)
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorText = nil
        image = nil
        cleanUp()

        do {
            let data = try await VaultStore.shared.decryptItemData(item)
            try Task.checkCancellation()

            switch item.mediaType {
            case .image:
                guard let decoded = UIImage(data: data) else {
                    errorText = "Could not display image."
                    isLoading = false
                    return
                }
                image = decoded

            case .video:
                let ext = UTType(item.uti)?.preferredFilenameExtension ?? "mov"
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(ext)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
                videoURL = url
                let newPlayer = AVPlayer(url: url)
                player = newPlayer
                if isActive {
                    newPlayer.play()
                }

            case .file:
                errorText = "Preview not available for this file type."
            }
        } catch is CancellationError {
            return
        } catch {
            errorText = error.localizedDescription
        }

        isLoading = false
    }

    @MainActor
    private func cleanUp() {
        player?.pause()
        player = nil
        if let videoURL {
            try? FileManager.default.removeItem(at: videoURL)
            self.videoURL = nil
        }
    }
}
