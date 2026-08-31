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

    /// Drives the photo timer only. Loading is keyed separately on the index so pausing no longer
    /// reloads the item — which used to restart videos from the beginning.
    private struct AdvanceKey: Hashable {
        let index: Int
        let isPlaying: Bool
        let isLoading: Bool
        let isZoomed: Bool
        let settingsToken: UUID
    }

    let items: [VaultItem]
    let mode: Mode
    let store: VaultStore
    let paths: VaultPaths
    var startIndex: Int = 0

    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentIndex = 0
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var videoURL: URL?
    @State private var isLoading = true
    @State private var isPlaying = true
    @State private var errorText: String?
    @State private var controlsVisible = true
    @State private var showSettings = false
    @State private var settingsToken = UUID()
    @State private var isZoomed = false

    private var currentItem: VaultItem {
        items[currentIndex]
    }

    private var currentMode: Mode {
        guard items.indices.contains(currentIndex) else { return mode }
        return currentItem.mediaType == .video ? .videos : .photos
    }

    private var photoDuration: Duration {
        .seconds(VaultConfig.load(from: paths).photoSlideshowSeconds)
    }

    private var videoRate: Float {
        VaultConfig.load(from: paths).videoPlaybackRate
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Media always occupies the whole screen. Insetting it only while the controls show
            // resized it on every toggle and left the photo off-centre, because the safe area is
            // not symmetrical.
            Group {
                if isLoading {
                    ProgressView()
                        .tint(.white)
                } else if let image {
                    ZoomableImageView(
                        image: image,
                        accessibilityTitle: currentItem.displayName,
                        onTap: toggleControls,
                        onNext: advance,
                        onPrevious: previous,
                        isZoomed: $isZoomed
                    )
                    .id(currentItem.id)
                    .transition(.opacity)
                } else if let player {
                    ProtectedVideoLayerView(player: player)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: toggleControls)
                } else if let errorText {
                    ContentUnavailableView(
                        "Unable to Play",
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorText)
                    )
                    .foregroundStyle(.white)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: toggleControls)
                }
            }
            .ignoresSafeArea()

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
        .task(id: currentIndex) {
            await loadCurrentItem()
        }
        .task(
            id: AdvanceKey(
                index: currentIndex,
                isPlaying: isPlaying,
                isLoading: isLoading,
                isZoomed: isZoomed,
                settingsToken: settingsToken
            )
        ) {
            // A zoomed-in photo stays put; advancing out from under an inspection is jarring.
            guard currentMode == .photos, isPlaying, !isLoading, !isZoomed, errorText == nil else { return }
            try? await Task.sleep(for: photoDuration)
            guard !Task.isCancelled else { return }
            advance()
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { notification in
            guard currentMode == .videos,
                  isPlaying,
                  let finished = notification.object as? AVPlayerItem,
                  finished === player?.currentItem else { return }
            advance()
        }
        .sheet(isPresented: $showSettings) {
            SlideshowSettingsSheet(mode: currentMode, paths: paths) {
                settingsToken = UUID()
                if currentMode == .videos, isPlaying {
                    player?.rate = videoRate
                }
            }
        }
        .onDisappear {
            OrientationLock.lockPortrait()
            cleanUpVideo()
        }
        .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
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
                .accessibilityLabel("Close slideshow")
                .accessibilityIdentifier("slideshow.close")

                Spacer()

                Text("\(currentIndex + 1) of \(items.count)")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .background(.ultraThinMaterial, in: Capsule())
                    .accessibilityLabel("Slideshow position")
                    .accessibilityValue("\(currentIndex + 1) of \(items.count)")

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 42, height: 42)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Slideshow settings")
                .accessibilityIdentifier("slideshow.settings")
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
                .accessibilityLabel("Previous item")
                .accessibilityIdentifier("slideshow.previous")

                Button {
                    togglePlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .frame(width: 58, height: 58)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel(isPlaying ? "Pause slideshow" : "Play slideshow")
                .accessibilityIdentifier("slideshow.playPause")

                Button {
                    advance()
                } label: {
                    Image(systemName: "forward.fill")
                }
                .accessibilityLabel("Next item")
                .accessibilityIdentifier("slideshow.next")
            }
            .font(.title3.weight(.semibold))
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
            switch currentItem.mediaType {
            case .image:
                let data = try await store.decryptItemData(currentItem)
                try Task.checkCancellation()
                guard let decoded = UIImage(data: data) else {
                    throw SecurityError.invalidBlob
                }
                image = decoded

            case .video:
                let url = try await VaultTempExport.decryptToTempFile(currentItem, store: store)
                try Task.checkCancellation()
                videoURL = url
                let newPlayer = AVPlayer(url: url)
                newPlayer.volume = VaultConfig.load(from: paths).videoVolume
                player = newPlayer
                if isPlaying {
                    newPlayer.playImmediately(atRate: videoRate)
                }

            case .file:
                errorText = "This item can’t play in the slideshow."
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
            VaultTempExport.removeTempFile(videoURL)
            self.videoURL = nil
        }
    }

    private func toggleControls() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            controlsVisible.toggle()
        }
    }

    private func togglePlayback() {
        isPlaying.toggle()
        if currentMode == .videos {
            if isPlaying {
                player?.playImmediately(atRate: videoRate)
            } else {
                player?.pause()
            }
        }
    }

    private func advance() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            currentIndex = (currentIndex + 1) % items.count
        }
    }

    private func previous() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            currentIndex = (currentIndex - 1 + items.count) % items.count
        }
    }
}
