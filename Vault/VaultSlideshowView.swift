import SwiftUI
import AVKit
import UniformTypeIdentifiers

/// Full-screen playback for one encrypted media section.
/// Photos advance every five seconds; videos advance when playback finishes.
struct VaultSlideshowView: View {
    enum Mode {
        case photos
        case videos
    }

    private struct PlaybackKey: Hashable {
        let index: Int
        let isPlaying: Bool
    }

    let items: [VaultItem]
    let mode: Mode
    var startIndex: Int = 0

    @Environment(\.dismiss) private var dismiss
    @State private var currentIndex = 0
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var videoURL: URL?
    @State private var isLoading = true
    @State private var isPlaying = true
    @State private var errorText: String?
    @State private var controlsVisible = true

    private var currentItem: VaultItem {
        items[currentIndex]
    }

    private var photoDuration: Duration {
        .seconds(VaultConfig.load().photoSlideshowSeconds)
    }

    private var videoRate: Float {
        VaultConfig.load().videoPlaybackRate
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Group {
                if isLoading {
                    ProgressView()
                        .tint(.white)
                } else if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .transition(.opacity)
                } else if let player {
                    TappableVideoPlayer(
                        player: player,
                        showsControls: false,
                        onTap: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                controlsVisible.toggle()
                            }
                        }
                    )
                    .ignoresSafeArea()
                } else if let errorText {
                    ContentUnavailableView(
                        "Unable to Play",
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorText)
                    )
                    .foregroundStyle(.white)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) {
                    controlsVisible.toggle()
                }
            }

            if controlsVisible {
                controls
                    .transition(.opacity)
            }
        }
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        .onAppear {
            OrientationLock.allowLandscape()
            let clamped = min(max(startIndex, 0), max(items.count - 1, 0))
            currentIndex = clamped
        }
        .task(id: PlaybackKey(index: currentIndex, isPlaying: isPlaying)) {
            await loadCurrentItem()

            guard mode == .photos, isPlaying, errorText == nil else { return }
            try? await Task.sleep(for: photoDuration)
            guard !Task.isCancelled else { return }
            advance()
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { notification in
            guard mode == .videos,
                  isPlaying,
                  let finished = notification.object as? AVPlayerItem,
                  finished === player?.currentItem else { return }
            advance()
        }
        .onDisappear {
            OrientationLock.lockPortrait()
            cleanUpVideo()
        }
    }

    private var controls: some View {
        VStack {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 42, height: 42)
                        .background(.ultraThinMaterial, in: Circle())
                }

                Spacer()

                Text("\(currentIndex + 1) of \(items.count)")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .foregroundStyle(.white)
            .padding()

            Spacer()

            HStack(spacing: 34) {
                Button {
                    previous()
                } label: {
                    Image(systemName: "backward.fill")
                }

                Button {
                    togglePlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .frame(width: 58, height: 58)
                        .background(.ultraThinMaterial, in: Circle())
                }

                Button {
                    advance()
                } label: {
                    Image(systemName: "forward.fill")
                }
            }
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.bottom, 28)
        }
    }

    @MainActor
    private func loadCurrentItem() async {
        isLoading = true
        errorText = nil
        image = nil
        cleanUpVideo()

        do {
            let data = try await VaultStore.shared.decryptItemData(currentItem)
            try Task.checkCancellation()

            switch mode {
            case .photos:
                guard let decoded = UIImage(data: data) else {
                    throw SecurityError.invalidBlob
                }
                image = decoded

            case .videos:
                let ext = UTType(currentItem.uti)?.preferredFilenameExtension ?? "mov"
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(ext)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
                videoURL = url
                let newPlayer = AVPlayer(url: url)
                player = newPlayer
                if isPlaying {
                    newPlayer.playImmediately(atRate: videoRate)
                }
            }
        } catch is CancellationError {
            return
        } catch {
            errorText = error.localizedDescription
        }

        isLoading = false
    }

    @MainActor
    private func cleanUpVideo() {
        player?.pause()
        player = nil
        if let videoURL {
            try? FileManager.default.removeItem(at: videoURL)
            self.videoURL = nil
        }
    }

    private func togglePlayback() {
        isPlaying.toggle()
        if mode == .videos {
            if isPlaying {
                player?.playImmediately(atRate: videoRate)
            } else {
                player?.pause()
            }
        }
    }

    private func advance() {
        withAnimation(.easeInOut(duration: 0.25)) {
            currentIndex = (currentIndex + 1) % items.count
        }
    }

    private func previous() {
        withAnimation(.easeInOut(duration: 0.25)) {
            currentIndex = (currentIndex - 1 + items.count) % items.count
        }
    }
}
