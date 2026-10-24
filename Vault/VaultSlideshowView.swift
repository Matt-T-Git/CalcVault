import SwiftUI
import AVKit
import AVFoundation
import Combine
import UniformTypeIdentifiers

/// Full-screen playback for one encrypted media section.
/// Photos advance on a timer; videos and audio advance when playback finishes.
struct VaultSlideshowView: View {
    enum Mode {
        case photos
        case videos
        case audio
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
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var currentIndex = 0
    @State private var image: UIImage?
    @State private var artwork: UIImage?
    @State private var player: AVPlayer?
    @State private var videoURL: URL?
    @State private var isLoading = true
    @State private var isPlaying = true
    @State private var errorText: String?
    @State private var controlsVisible = true
    @State private var showSettings = false
    @State private var settingsToken = UUID()
    @State private var isZoomed = false
    /// A video that finishes while zoomed waits, then advances once it returns to fit.
    @State private var advanceAfterZoom = false
    @State private var videoContentSize: CGSize = .zero
    /// Drives the slow-zoom transform. Reset for each photo.
    @State private var kenBurns = false

    private var currentItem: VaultItem {
        items[currentIndex]
    }

    private var currentMode: Mode {
        guard items.indices.contains(currentIndex) else { return mode }
        switch currentItem.mediaType {
        case .audio: return .audio
        case .video: return .videos
        case .image, .file, .password: return .photos
        }
    }

    private var playsToEnd: Bool {
        currentMode == .videos || currentMode == .audio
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
                    .scaleEffect(kenBurnsScale)
                    .offset(kenBurnsOffset)
                    .id(currentItem.id)
                    .transition(photoChangeTransition)
                } else if player != nil, currentItem.mediaType == .audio {
                    audioStage
                } else if let player {
                    ZoomableContentView(
                        contentSize: videoContentSize,
                        accessibilityLabelText: "Video, \(currentItem.displayName)",
                        onTap: toggleControls,
                        onNext: advance,
                        onPrevious: previous,
                        nextAccessibilityName: "Next item",
                        previousAccessibilityName: "Previous item",
                        isZoomed: $isZoomed
                    ) {
                        ProtectedVideoLayerView(player: player)
                    }
                    .id(currentItem.id)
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
            await startKenBurnsIfNeeded()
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
            guard playsToEnd,
                  isPlaying,
                  let finished = notification.object as? AVPlayerItem,
                  finished === player?.currentItem else { return }
            if isZoomed {
                advanceAfterZoom = true
                return
            }
            advance()
        }
        .onChange(of: isZoomed) { _, zoomed in
            guard !zoomed, advanceAfterZoom else { return }
            advanceAfterZoom = false
            advance()
        }
        .sheet(isPresented: $showSettings) {
            SlideshowSettingsSheet(mode: currentMode, paths: paths) {
                settingsToken = UUID()
                if playsToEnd, isPlaying {
                    player?.rate = videoRate
                }
            }
        }
        .onDisappear {
            OrientationLock.lockPortrait()
            cleanUpVideo()
        }
        .onChange(of: session.isObscured) { _, obscured in
            if obscured {
                player?.pause()
                isPlaying = false
                VaultForegroundAudioSession.deactivate()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultDidLock)) { _ in
            player?.pause()
            isPlaying = false
            VaultForegroundAudioSession.deactivate()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
            handleAudioInterruption(notification)
        }
        .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
    }

    private var audioStage: some View {
        GeometryReader { proxy in
            VStack(spacing: 20) {
                if let artwork {
                    ProtectedImageView(image: artwork, contentMode: .scaleAspectFit)
                        .frame(maxWidth: 280, maxHeight: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "waveform")
                        .font(.largeTitle.weight(.medium))
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                }
                Text(currentItem.displayName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .onTapGesture { (location: CGPoint) in
                handleSideTap(at: location, in: proxy.size)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Audio, \(currentItem.displayName)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Previous item", previous)
            .accessibilityAction(named: "Next item", advance)
        }
    }

    private var controls: some View {
        VStack {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Close slideshow")
                .accessibilityIdentifier("slideshow.close")

                Spacer()

                Text("\(currentIndex + 1) of \(items.count)")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(.ultraThinMaterial, in: Capsule())
                    .accessibilityLabel("Slideshow position")
                    .accessibilityValue("\(currentIndex + 1) of \(items.count)")

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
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
                        .font(.title2.weight(.semibold))
                        .frame(minWidth: 58, minHeight: 58)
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

    private var usesAnimatedPhotoChange: Bool {
        currentMode == .photos && photoSlideshowTransition == .fade && !reduceMotion
    }

    private var photoChangeTransition: AnyTransition {
        usesAnimatedPhotoChange ? .opacity : .identity
    }

    private var photoSlideshowTransition: PhotoSlideshowTransition {
        reduceMotion && VaultConfig.load(from: paths).photoSlideshowTransition == .fade
            ? .cut
            : VaultConfig.load(from: paths).photoSlideshowTransition
    }

    private var kenBurnsScale: CGFloat {
        guard currentMode == .photos,
              photoSlideshowTransition == .slowZoom,
              !reduceMotion,
              !isZoomed,
              kenBurns else { return 1 }
        return 1.1
    }

    private var kenBurnsOffset: CGSize {
        guard kenBurnsScale > 1 else { return .zero }
        let sign: CGFloat = currentIndex.isMultiple(of: 2) ? 1 : -1
        return CGSize(width: 18 * sign, height: 12 * sign)
    }

    @MainActor
    private func startKenBurnsIfNeeded() async {
        kenBurns = false
        guard currentMode == .photos,
              VaultConfig.load(from: paths).photoSlideshowTransition == .slowZoom,
              !reduceMotion,
              image != nil else { return }
        try? await Task.sleep(for: .milliseconds(40))
        guard !Task.isCancelled else { return }
        withAnimation(.linear(duration: VaultConfig.load(from: paths).photoSlideshowSeconds)) {
            kenBurns = true
        }
    }

    @MainActor
    private func loadCurrentItem() async {
        let holdOutgoingPhoto = currentMode == .photos && photoSlideshowTransition != .cut && image != nil
        isLoading = !holdOutgoingPhoto
        errorText = nil
        if !holdOutgoingPhoto {
            image = nil
        }
        kenBurns = false
        artwork = nil
        videoContentSize = .zero
        advanceAfterZoom = false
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

            case .video, .audio:
                let url = try await VaultTempExport.decryptToTempFile(currentItem, store: store)
                try Task.checkCancellation()
                videoURL = url
                if currentItem.mediaType == .audio,
                   let thumb = try? await store.loadThumbnail(currentItem.id),
                   let decoded = UIImage(data: thumb) {
                    artwork = decoded
                }
                let newPlayer = AVPlayer(url: url)
                VaultVideoOutput.apply(to: newPlayer, airPlayEnabled: false)
                newPlayer.volume = VaultConfig.load(from: paths).videoVolume
                player = newPlayer
                if currentItem.mediaType == .audio {
                    VaultForegroundAudioSession.activate()
                }
                if isPlaying {
                    newPlayer.playImmediately(atRate: videoRate)
                }

            case .file, .password:
                errorText = "This item can’t play in the slideshow."
            }
        } catch is CancellationError {
            return
        } catch {
            errorText = error.localizedDescription
        }

        isLoading = false
        // Stay alive on this task so the frame size can arrive after the player is ready.
        guard errorText == nil, currentItem.mediaType == .video, let item = player?.currentItem else { return }
        await trackVideoPresentationSize(of: item)
    }

    @MainActor
    private func cleanUpVideo() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        VaultForegroundAudioSession.deactivate()
        if let videoURL {
            VaultTempExport.removeTempFile(videoURL)
            self.videoURL = nil
        }
    }

    private func handleSideTap(at location: CGPoint, in container: CGSize) {
        switch SlideshowSideTap.target(
            x: location.x,
            width: container.width,
            layoutDirection: layoutDirection,
            isZoomed: isZoomed
        ) {
        case .previous:
            previous()
        case .next:
            advance()
        case .toggle:
            toggleControls()
        }
    }

    @MainActor
    private func trackVideoPresentationSize(of item: AVPlayerItem) async {
        // Failure is Never, so cancellation ends the sequence instead of throwing.
        for await size in item.publisher(for: \.presentationSize).values {
            if size.width > 1, size.height > 1 {
                videoContentSize = size
            }
        }
    }

    private func toggleControls() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            controlsVisible.toggle()
        }
    }

    private func togglePlayback() {
        isPlaying.toggle()
        if playsToEnd {
            if isPlaying {
                if currentMode == .audio {
                    VaultForegroundAudioSession.activate()
                }
                player?.playImmediately(atRate: videoRate)
            } else {
                player?.pause()
            }
        }
    }

    private func advance() {
        advanceAfterZoom = false
        isZoomed = false
        let animation: Animation? = usesAnimatedPhotoChange ? .easeInOut(duration: 0.45) : nil
        withAnimation(animation) {
            currentIndex = (currentIndex + 1) % items.count
        }
    }

    private func previous() {
        advanceAfterZoom = false
        isZoomed = false
        let animation: Animation? = usesAnimatedPhotoChange ? .easeInOut(duration: 0.45) : nil
        withAnimation(animation) {
            currentIndex = (currentIndex - 1 + items.count) % items.count
        }
    }

    private func handleAudioInterruption(_ notification: Notification) {
        guard currentMode == .audio else { return }
        guard let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        switch type {
        case .began:
            player?.pause()
            isPlaying = false
        case .ended:
            let optionsValue = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            guard options.contains(.shouldResume),
                  session.isUnlocked,
                  session.route == .vault,
                  !session.isObscured else { return }
            VaultForegroundAudioSession.activate()
            player?.playImmediately(atRate: videoRate)
            isPlaying = true
        @unknown default:
            break
        }
    }
}
