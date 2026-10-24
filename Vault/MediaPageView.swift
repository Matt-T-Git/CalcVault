import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

/// One page of the media viewer. Each page decrypts its own item so neighbours can preload
/// while a swipe is in flight, and releases its player and temporary file when it scrolls away.
struct MediaPageView: View {
    let item: VaultItem
    let store: VaultStore
    let paths: VaultPaths
    let isActive: Bool
    let reloadToken: UUID
    let onTap: () -> Void
    let onDismiss: () -> Void
    let videoFillsScreen: Bool
    /// Surfaced to the viewer so playback controls can live outside the paging container,
    /// where they respect the safe area.
    @Binding var activePlayer: AVPlayer?
    /// Plaintext file for the active video. Picture in Picture keeps this file when Memory locks.
    @Binding var activeVideoURL: URL?
    /// True while this page’s media is pinched or double-tap zoomed; disables paging and dismiss.
    @Binding var isZoomed: Bool
    var pictureInPicture: VaultPictureInPictureController?
    var onDocumentSaved: (() async -> Void)? = nil

    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var artwork: UIImage?
    @State private var player: AVPlayer?
    @State private var videoURL: URL?
    @State private var errorText: String?
    @State private var isLoading = true
    @State private var dismissDrag: CGFloat = 0
    /// Local zoom state so inactive neighbours can reset without fighting the shared binding.
    @State private var pageZoomed = false
    /// Bumped to restart a load that was cancelled mid-decrypt, which a fast swipe can do.
    @State private var loadAttempt = 0
    /// True until the first load has adopted the player Picture in Picture handed back.
    /// That load must not tear the player down the way a reload would.
    @State private var isSeededFromPictureInPicture = false

    private struct LoadKey: Hashable {
        let reloadToken: UUID
        let attempt: Int
    }

    init(
        item: VaultItem,
        store: VaultStore,
        paths: VaultPaths,
        isActive: Bool,
        reloadToken: UUID,
        onTap: @escaping () -> Void,
        onDismiss: @escaping () -> Void,
        videoFillsScreen: Bool,
        activePlayer: Binding<AVPlayer?>,
        activeVideoURL: Binding<URL?>,
        isZoomed: Binding<Bool>,
        pictureInPicture: VaultPictureInPictureController? = nil,
        onDocumentSaved: (() async -> Void)? = nil
    ) {
        self.item = item
        self.store = store
        self.paths = paths
        self.isActive = isActive
        self.reloadToken = reloadToken
        self.onTap = onTap
        self.onDismiss = onDismiss
        self.videoFillsScreen = videoFillsScreen
        _activePlayer = activePlayer
        _activeVideoURL = activeVideoURL
        _isZoomed = isZoomed
        self.pictureInPicture = pictureInPicture
        self.onDocumentSaved = onDocumentSaved
        // Returning from Picture in Picture reopens this page. Starting with the player it is
        // already using means the first frame is the video, not a spinner on black.
        if item.id == pictureInPicture?.browsingItemID,
           let restored = pictureInPicture?.playerForRestore() {
            _player = State(initialValue: restored)
            _videoURL = State(initialValue: pictureInPicture?.restoreFileURL)
            _isSeededFromPictureInPicture = State(initialValue: true)
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if item.mediaType == .file {
                // Quick Look scrolls vertically, so a dismiss drag would fight its own gestures.
                // Text documents stay free of that tap so the editor can place the cursor.
                DocumentPreviewView(item: item, isActive: isActive, store: store, onSaved: onDocumentSaved)
                    .modifier(DocumentTapModifier(enabled: !isEditableDocument, action: onTap))
            } else {
                mediaContent
                    // Filling the page makes the letterboxed area either side of the media
                    // draggable too, rather than only the media itself.
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .scaleEffect(dismissScale)
                    .offset(y: dismissDrag)
                    // Simultaneous so a horizontal swipe still pages: the paging container only
                    // moves on horizontal drags, leaving vertical ones to this gesture.
                    .simultaneousGesture(swipeToDismiss)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: image != nil)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: player != nil)
        .contentShape(Rectangle())
        .task(id: LoadKey(reloadToken: reloadToken, attempt: loadAttempt)) { await load() }
        .onChange(of: isActive) { _, active in
            if !active {
                pageZoomed = false
                if isZoomed { isZoomed = false }
            } else {
                isZoomed = pageZoomed
            }

            if let player {
                if active {
                    if item.mediaType == .video, let videoURL {
                        pictureInPicture?.noteInlineFile(videoURL)
                    }
                    play(player)
                } else if pictureInPicture?.owns(player) != true {
                    player.pause()
                }
            } else if active, needsReload {
                loadAttempt += 1
            }
            publishActivePlayer()
        }
        .onChange(of: pageZoomed) { _, zoomed in
            guard isActive else { return }
            isZoomed = zoomed
        }
        // Publishing on the player itself removes any dependence on the order in which the
        // outgoing and incoming pages are told their active state changed.
        .onChange(of: player) { _, _ in publishActivePlayer() }
        .onDisappear(perform: cleanUp)
    }

    @ViewBuilder
    private var mediaContent: some View {
        if let image {
            ZoomableContentView(
                contentSize: image.size,
                accessibilityLabelText: "Photo, \(item.displayName)",
                onTap: onTap,
                isZoomed: $pageZoomed
            ) {
                ProtectedImageView(image: image, contentMode: .scaleAspectFit)
                    .aspectRatio(image.size, contentMode: .fit)
            }
            .transition(.opacity)
        } else if player != nil, item.mediaType == .audio {
            audioStage
                .transition(.opacity)
        } else if let player {
            ZoomableContentView(
                contentSize: videoContentSize(for: player),
                accessibilityLabelText: "Video, \(item.displayName)",
                onTap: onTap,
                isZoomed: $pageZoomed
            ) {
                ProtectedVideoLayerView(
                    player: player,
                    videoGravity: videoFillsScreen ? .resizeAspectFill : .resizeAspect,
                    allowsPictureInPicture: isActive && session.pictureInPictureEnabled,
                    pictureInPicture: pictureInPicture
                )
            }
            .transition(.opacity)
        } else if let errorText {
            Text(errorText)
                .font(.footnote)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding()
                .onTapGesture(perform: onTap)
        } else if isLoading {
            ProgressView()
                .tint(.white)
                .accessibilityLabel("Loading \(item.displayName)")
                .onTapGesture(perform: onTap)
        }
    }

    private var audioStage: some View {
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
            Text(item.displayName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Audio, \(item.displayName)")
        .accessibilityAddTraits(.isButton)
    }

    /// Shrinks slightly as the media is pulled away, so the drag reads as a dismissal.
    private var dismissScale: CGFloat {
        guard !reduceMotion else { return 1 }
        return max(1 - abs(dismissDrag) / 1400, 0.88)
    }

    private var swipeToDismiss: some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { value in
                guard !pageZoomed else { return }
                guard abs(value.translation.height) > abs(value.translation.width) else { return }
                dismissDrag = value.translation.height
            }
            .onEnded { value in
                guard !pageZoomed else {
                    dismissDrag = 0
                    return
                }
                let isVertical = abs(value.translation.height) > abs(value.translation.width)
                let flung = value.predictedEndTranslation.height > 260
                if isVertical, dismissDrag > 130 || flung {
                    onDismiss()
                } else {
                    withAnimation(
                        reduceMotion
                            ? .easeOut(duration: 0.2)
                            : .spring(response: 0.32, dampingFraction: 0.86)
                    ) {
                        dismissDrag = 0
                    }
                }
            }
    }

    private var isEditableDocument: Bool {
        guard item.mediaType == .file, let type = UTType(item.uti) else { return false }
        return type.conforms(to: .text) || type.conforms(to: .sourceCode)
    }

    /// Presentation size when ready; otherwise `.zero` so double-tap falls back to ~2×.
    private func videoContentSize(for player: AVPlayer) -> CGSize {
        let size = player.currentItem?.presentationSize ?? .zero
        if size.width > 1, size.height > 1 {
            return size
        }
        return .zero
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorText = nil
        image = nil
        artwork = nil
        pageZoomed = false

        if isSeededFromPictureInPicture, let player {
            isSeededFromPictureInPicture = false
            VaultPictureInPictureController.log.info(
                "MediaPageView.load adopting restored player=\(String(describing: ObjectIdentifier(player))) item=\(player.currentItem != nil)"
            )
            if isActive {
                play(player)
            }
            publishActivePlayer()
            isLoading = false
            return
        }
        cleanUp()

        guard item.mediaType != .file, item.mediaType != .password else {
            isLoading = false
            return
        }

        do {
            switch item.mediaType {
            case .image:
                let data = try await store.decryptItemData(item)
                try Task.checkCancellation()
                guard let decoded = UIImage(data: data) else {
                    errorText = "Could not display image."
                    isLoading = false
                    return
                }
                image = decoded

            case .video:
                try await loadPlayer()

            case .audio:
                try await loadPlayer()
                if let thumb = try? await store.loadThumbnail(item.id),
                   let decoded = UIImage(data: thumb) {
                    artwork = decoded
                }

            case .file, .password:
                break
            }
        } catch is CancellationError {
            // A cancelled decrypt leaves nothing to show, so the spinner has to be cleared:
            // becoming active again is what triggers the retry.
            isLoading = false
            return
        } catch {
            errorText = error.localizedDescription
        }

        isLoading = false
    }

    /// True once a load has finished or been abandoned without producing anything to show.
    private var needsReload: Bool {
        image == nil && player == nil && errorText == nil && !isLoading
    }

    private func loadPlayer() async throws {
        let url = try await VaultTempExport.decryptToTempFile(item, store: store)
        try Task.checkCancellation()
        videoURL = url
        let newPlayer = AVPlayer(url: url)
        VaultPictureInPictureController.log.info(
            "MediaPageView.loadPlayer new player=\(String(describing: ObjectIdentifier(newPlayer))) active=\(isActive) item=\(item.id)"
        )
        VaultVideoOutput.apply(
            to: newPlayer,
            airPlayEnabled: item.mediaType == .video && session.airPlayEnabled
        )
        // Hardware volume is controlled from MediaViewer; keep the player unattenuated.
        newPlayer.volume = 1
        player = newPlayer
        if item.mediaType == .video, isActive {
            pictureInPicture?.noteInlineFile(url)
        }
        if isActive {
            play(newPlayer)
        }
        publishActivePlayer()
    }

    /// `playImmediately` starts as soon as enough is buffered rather than waiting on the
    /// player's own rate ramp, which is what made a freshly swiped-to video sit still.
    private func play(_ player: AVPlayer) {
        if item.mediaType == .audio {
            VaultForegroundAudioSession.activate()
        } else if item.mediaType == .video, session.pictureInPictureEnabled || session.airPlayEnabled {
            VaultForegroundAudioSession.activate(forVideo: true)
        }
        if let duration = player.currentItem?.duration.seconds,
           duration.isFinite,
           player.currentTime().seconds >= duration - 0.05 {
            player.seek(to: .zero)
        }
        player.playImmediately(atRate: 1)
    }

    /// Only the active page owns the shared control target. The identity check stops a page that
    /// is being swiped away from clearing the player its successor just published.
    @MainActor
    private func publishActivePlayer() {
        if isActive {
            activePlayer = player
            activeVideoURL = item.mediaType == .video ? videoURL : nil
        } else if activePlayer === player {
            activePlayer = nil
            activeVideoURL = nil
        }
    }

    @MainActor
    private func cleanUp() {
        if activePlayer === player {
            activePlayer = nil
            activeVideoURL = nil
        }
        if pictureInPicture?.adoptIfHolding(player: player, fileURL: videoURL) == true {
            player = nil
            videoURL = nil
            return
        }
        pictureInPicture?.noteInlineFile(nil)
        if player != nil {
            VaultPictureInPictureController.log.info("MediaPageView.cleanUp tearing down player active=\(isActive) item=\(item.id)")
        }
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        if let videoURL {
            VaultTempExport.removeTempFile(videoURL)
            self.videoURL = nil
        }
    }
}

/// Applies a tap only for documents that are not being edited.
private struct DocumentTapModifier: ViewModifier {
    let enabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.onTapGesture(perform: action)
        } else {
            content
        }
    }
}
