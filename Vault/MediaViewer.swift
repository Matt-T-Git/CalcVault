import SwiftUI
import AVFoundation
import UIKit

struct MediaViewer: View {
    let store: VaultStore
    let paths: VaultPaths
    var onEdited: ((VaultItem, ImageEditView.SaveOutcome) async -> Void)? = nil
    var onToggleFavorite: ((VaultItem) async -> Void)? = nil
    var onToggleHidden: ((VaultItem) async -> Void)? = nil
    var onRename: ((VaultItem) -> Void)? = nil
    var onMove: ((VaultItem) -> Void)? = nil
    var onShare: ((VaultItem) -> Void)? = nil
    var onSaveToPhotos: ((VaultItem) -> Void)? = nil
    var onCopy: ((VaultItem) async -> Void)? = nil
    var onLibraryChanged: (() async -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
    @State private var brightness: Float = 1
    @State private var showBrightness = false
    @State private var systemBrightness: CGFloat?
    @State private var videoFillsScreen = false
    @State private var chromeInteractionToken = UUID()
    @State private var isLandscape = false
    @State private var isPageZoomed = false
    @State private var activeVideoURL: URL?
    @State private var documentEdits = DocumentEditGate()
    @State private var showDiscardEdits = false
    private var pictureInPicture: VaultPictureInPictureController { .shared }

    /// Restarting the auto-hide countdown is driven entirely by these flags: pausing, scrubbing,
    /// opening a level slider or revealing the chrome all change one of them.
    private struct AutoHideKey: Hashable {
        let isImmersive: Bool
        let isVideoPlaying: Bool
        let slidersOpen: Bool
        /// Bumped by controls that change none of the above, such as skipping.
        let interactionToken: UUID
    }

    /// Keyed on the levels too, so each adjustment restarts the sliders' own countdown.
    private struct LevelHideKey: Hashable {
        let showVolume: Bool
        let showBrightness: Bool
        let volume: Float
        let brightness: Float
    }

    init(
        items: [VaultItem],
        startItem: VaultItem,
        store: VaultStore = .shared,
        paths: VaultPaths = VaultPaths(),
        onEdited: ((VaultItem, ImageEditView.SaveOutcome) async -> Void)? = nil,
        onToggleFavorite: ((VaultItem) async -> Void)? = nil,
        onToggleHidden: ((VaultItem) async -> Void)? = nil,
        onRename: ((VaultItem) -> Void)? = nil,
        onMove: ((VaultItem) -> Void)? = nil,
        onShare: ((VaultItem) -> Void)? = nil,
        onSaveToPhotos: ((VaultItem) -> Void)? = nil,
        onCopy: ((VaultItem) async -> Void)? = nil,
        onLibraryChanged: (() async -> Void)? = nil
    ) {
        self.store = store
        self.paths = paths
        self.onEdited = onEdited
        self.onToggleFavorite = onToggleFavorite
        self.onToggleHidden = onToggleHidden
        self.onRename = onRename
        self.onMove = onMove
        self.onShare = onShare
        self.onSaveToPhotos = onSaveToPhotos
        self.onCopy = onCopy
        self.onLibraryChanged = onLibraryChanged
        _items = State(initialValue: items)
        _currentIndex = State(
            initialValue: items.firstIndex(where: { $0.id == startItem.id }) ?? 0
        )
        _favoriteIDs = State(
            initialValue: Set(items.filter(\.isFavorite).map(\.id))
        )
        // Coming back from Picture in Picture continues a video that was already playing
        // unattended, so it lands without chrome, as it was before the window opened.
        _isImmersive = State(initialValue: VaultPictureInPictureController.shared.isReturningInline)
    }

    private var currentItem: VaultItem {
        items[currentIndex]
    }

    private var isCurrentFavorite: Bool {
        favoriteIDs.contains(currentItem.id)
    }

    private var isPlayingAudio: Bool {
        currentItem.mediaType == .audio
    }

    @ViewBuilder
    private var brightnessOverlay: some View {
        if showBrightness, activePlayer != nil, !isImmersive, !isPlayingAudio {
            VerticalLevelSlider(
                value: $brightness,
                icon: "sun.max.fill",
                zeroIcon: "sun.min.fill",
                accessibilityTitle: "Brightness"
            )
            .padding(.leading, 18)
            .transition(.move(edge: .leading).combined(with: .opacity))
        }
    }

    private func mediaPage(item: VaultItem, index: Int) -> some View {
        MediaPageView(
            item: item,
            store: store,
            paths: paths,
            isActive: index == currentIndex,
            reloadToken: reloadToken,
            onTap: toggleImmersive,
            onDismiss: { requestClose() },
            videoFillsScreen: videoFillsScreen,
            activePlayer: $activePlayer,
            activeVideoURL: $activeVideoURL,
            isZoomed: $isPageZoomed,
            pictureInPicture: pictureInPicture,
            onDocumentSaved: { await onLibraryChanged?() }
        )
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentIndex) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    mediaPage(item: item, index: index)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            // Pan-while-zoomed would otherwise steal horizontal page swipes.
            .scrollDisabled(isPageZoomed)
            .ignoresSafeArea()
        }
        // Read as a background so tracking the orientation cannot affect the layout below.
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { isLandscape = proxy.size.width > proxy.size.height }
                    .onChange(of: proxy.size) { _, size in
                        isLandscape = size.width > size.height
                    }
            }
        }
        // Chrome is drawn rather than using a navigation bar: hiding a real bar changes the safe
        // area, which resized the video mid-animation. Fading overlays leaves layout untouched.
        .overlay(alignment: .top) {
            if !isImmersive {
                topBar.transition(.opacity)
            }
        }
        .overlay {
            if let activePlayer, !isImmersive {
                VideoPlaybackControls(
                    player: activePlayer,
                    isPlaying: $isVideoPlaying,
                    onInteraction: { chromeInteractionToken = UUID() },
                    isLandscape: isLandscape,
                    accessories: playbackAccessories,
                    showsAirPlay: showsAirPlayButton
                )
                .id(ObjectIdentifier(activePlayer))
                .ignoresSafeArea()
                .transition(.opacity)
            }
        }
        .overlay(alignment: .trailing) {
            if showVolume, activePlayer != nil, !isImmersive {
                VerticalLevelSlider(
                    value: $volume,
                    icon: "speaker.wave.2.fill",
                    zeroIcon: "speaker.slash.fill",
                    accessibilityTitle: "Volume",
                    onCommit: persistVolume
                )
                .padding(.trailing, 18)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .overlay(alignment: .leading) {
            brightnessOverlay
        }
        // VoiceOver's escape gesture stands in for the swipe-down dismissal, which is not
        // reachable when direct manipulation is routed to the screen reader.
        .accessibilityAction(.escape) {
            requestClose()
        }
        .accessibilityAction(named: "Previous item") {
            previousItem()
        }
        .accessibilityAction(named: "Next item") {
            nextItem()
        }
        .accessibilityAction(named: isImmersive ? "Show controls" : "Hide controls") {
            toggleImmersive()
        }
        .task(
            id: AutoHideKey(
                isImmersive: isImmersive,
                isVideoPlaying: isVideoPlaying,
                slidersOpen: showVolume || showBrightness,
                interactionToken: chromeInteractionToken
            )
        ) {
            guard !isImmersive, isVideoPlaying, !showVolume, !showBrightness,
                  !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.45)) {
                isImmersive = true
            }
        }
        .task(
            id: LevelHideKey(
                showVolume: showVolume,
                showBrightness: showBrightness,
                volume: volume,
                brightness: brightness
            )
        ) {
            guard showVolume || showBrightness else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            // The idle period counts for the whole chrome, so everything leaves together rather
            // than the bars lingering for another three seconds.
            withAnimation(.easeInOut(duration: 0.35)) {
                showVolume = false
                showBrightness = false
                if isVideoPlaying {
                    isImmersive = true
                }
            }
        }
        .onChange(of: currentIndex) { _, _ in
            isPageZoomed = false
            if currentItem.mediaType != .audio, !videoLeavesTheApp {
                showBrightness = false
                VaultForegroundAudioSession.deactivate()
            } else if !isPlayingAudio {
                showBrightness = false
            }
            // Each new item starts with its chrome visible, otherwise the previous item's
            // auto-hide carries over and the new video appears to have no controls at all.
            withAnimation(.easeInOut(duration: 0.25)) {
                isImmersive = false
                showVolume = false
                showBrightness = false
            }
        }
        .onChange(of: volume) { _, level in
            activePlayer?.volume = level
        }
        .onChange(of: activePlayer) { _, player in
            player?.volume = volume
            // A page that finishes decrypting after it became the current one publishes its
            // player late, so starting playback here covers that ordering too.
            if let player {
                if videoLeavesTheApp {
                    VaultForegroundAudioSession.activate(forVideo: true)
                }
                player.playImmediately(atRate: 1)
                isVideoPlaying = true
            } else if !pictureInPicture.holdsPlayback {
                pictureInPicture.stop()
                isVideoPlaying = false
            }
        }
        .onChange(of: brightness) { _, level in
            UIScreen.main.brightness = CGFloat(level)
        }
        .statusBarHidden(isImmersive)
        .persistentSystemOverlays(isImmersive ? .hidden : .automatic)
        .onAppear {
            OrientationLock.allowLandscape()
            volume = VaultConfig.load(from: paths).videoVolume
            // Brightness is a device-wide setting, so the original level is put back on exit.
            let current = UIScreen.main.brightness
            systemBrightness = current
            brightness = Float(current)
        }
        .sheet(isPresented: $showInfo) {
            ImageInfoView(item: currentItem, store: store)
        }
        .fullScreenCover(isPresented: $showEdit) {
            let editedItem = currentItem
            ImageEditView(item: editedItem, store: store, onSaved: { outcome in
                if outcome == .overwritten {
                    reloadToken = UUID()
                }
                await onEdited?(editedItem, outcome)
            })
        }
        .onDisappear {
            if !pictureInPicture.holdsPlayback {
                OrientationLock.lockPortrait()
                stopExternalPlayback()
            }
            if let systemBrightness {
                UIScreen.main.brightness = systemBrightness
            }
        }
        .onChange(of: pictureInPicture.isActive) { _, active in
            guard active else { return }
            pictureInPicture.rememberBrowsingItem(currentItem.id)
            dismiss()
        }
        .onChange(of: session.isObscured) { _, obscured in
            if obscured {
                if pictureInPicture.continuePlaybackWhenObscured() {
                    return
                }
                stopForegroundAudio()
            }
        }
        .onChange(of: pictureInPicture.shouldPauseInline) { _, shouldPause in
            guard shouldPause else { return }
            pictureInPicture.clearPauseRequest()
            if session.isObscured {
                stopForegroundAudio()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultDidLock)) { _ in
            if !pictureInPicture.adoptIfHolding(player: activePlayer, fileURL: activeVideoURL) {
                stopExternalPlayback()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
            handleAudioInterruption(notification)
        }
        .environment(documentEdits)
        .overlay {
            if showDiscardEdits {
                ConfirmDialog(
                    title: "Discard changes?",
                    confirmTitle: "Discard",
                    message: {
                        Text("Your edits to this document won’t be saved.")
                    },
                    onCancel: { showDiscardEdits = false },
                    onConfirm: {
                        showDiscardEdits = false
                        documentEdits.hasUnsavedChanges = false
                        dismiss()
                    }
                )
            }
        }
        .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
    }

    private func requestClose() {
        if documentEdits.hasUnsavedChanges {
            showDiscardEdits = true
        } else {
            dismiss()
        }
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
                if currentItem.folderID != nil {
                    Button {
                        Task { await toggleHidden() }
                    } label: {
                        Label(
                            currentItem.isHiddenFromLibrary ? "Show in All" : "Hide from All",
                            systemImage: currentItem.isHiddenFromLibrary ? "eye" : "eye.slash"
                        )
                    }
                }
                Divider()
                Button { onShare?(currentItem) } label: {
                    Label("Share…", systemImage: "square.and.arrow.up")
                }
                if currentItem.mediaType.supportsPhotos {
                    Button { onSaveToPhotos?(currentItem) } label: {
                        Label("Save to Photos", systemImage: "square.and.arrow.down")
                    }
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
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Item options")

            Spacer(minLength: 8)

            VStack(spacing: 1) {
                Text(currentItem.displayName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.middle)
                if items.count > 1 {
                    Text("\(currentIndex + 1) of \(items.count)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.vaultSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Current item")
            .accessibilityValue("\(currentItem.displayName), \(currentIndex + 1) of \(items.count)")

            Spacer(minLength: 8)

            Button {
                requestClose()
            } label: {
                Text("Done")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private func persistVolume() {
        let level = volume
        Task {
            var config = VaultConfig.load(from: paths)
            config.videoVolume = level
            try? config.save(to: paths)
        }
    }

    private var showsPictureInPictureButton: Bool {
        session.pictureInPictureEnabled
            && !isPlayingAudio
            && currentItem.mediaType == .video
            && VaultPictureInPictureController.isSupported
    }

    private var showsAirPlayButton: Bool {
        session.airPlayEnabled && !isPlayingAudio && currentItem.mediaType == .video
    }

    /// Extra controls sit in their own row so another button is one more entry.
    /// AirPlay stays beside them because the system route picker is not a button.
    private var playbackAccessories: [PlaybackAccessory] {
        var items: [PlaybackAccessory] = []
        if !isPlayingAudio {
            items.append(
                PlaybackAccessory(
                    id: "media.brightness",
                    title: String(localized: "Brightness"),
                    systemImage: "sun.max.fill",
                    isOn: showBrightness,
                    accessibilityValue: showBrightness
                        ? String(localized: "Shown")
                        : String(localized: "Hidden"),
                    action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showBrightness.toggle()
                        }
                    }
                )
            )
        }
        items.append(
            PlaybackAccessory(
                id: "media.volume",
                title: String(localized: "Volume"),
                systemImage: volumeIcon,
                isOn: showVolume,
                accessibilityValue: String(localized: "\(Int(volume * 100)) percent"),
                action: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showVolume.toggle()
                    }
                }
            )
        )
        if !isPlayingAudio {
            items.append(
                PlaybackAccessory(
                    id: "media.fitFill",
                    title: videoFillsScreen
                        ? String(localized: "Fit Video to Screen")
                        : String(localized: "Fill Screen"),
                    systemImage: videoFillsScreen
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right",
                    isOn: videoFillsScreen,
                    accessibilityValue: videoFillsScreen
                        ? String(localized: "Fill")
                        : String(localized: "Fit"),
                    action: {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            videoFillsScreen.toggle()
                        }
                    }
                )
            )
        }
        if showsPictureInPictureButton {
            items.append(
                PlaybackAccessory(
                    id: "media.pictureInPicture",
                    title: String(localized: "Picture in Picture"),
                    systemImage: pictureInPicture.isActive ? "pip.exit" : "pip.enter",
                    isOn: pictureInPicture.isActive,
                    isEnabled: pictureInPicture.isActive || pictureInPicture.canStart,
                    accessibilityValue: pictureInPicture.isActive
                        ? String(localized: "On")
                        : String(localized: "Off"),
                    action: { pictureInPicture.toggle() }
                )
            )
        }
        return items
    }

    private var volumeIcon: String {
        if volume <= 0.001 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    /// Video with Picture in Picture or AirPlay needs a movie playback session so it can
    /// continue outside the app. Other video stays on the default session.
    private var videoLeavesTheApp: Bool {
        currentItem.mediaType == .video
            && (session.pictureInPictureEnabled || session.airPlayEnabled)
    }
    private func stopExternalPlayback() {
        VaultPictureInPictureController.log.info("MediaViewer.stopExternalPlayback presence=\(String(describing: VaultPictureInPictureController.presence))")
        pictureInPicture.stop()
        activePlayer?.pause()
        activePlayer?.replaceCurrentItem(with: nil)
        isVideoPlaying = false
        VaultForegroundAudioSession.deactivate()
    }

    private func stopForegroundAudio() {
        VaultPictureInPictureController.log.info("MediaViewer.stopForegroundAudio obscured=\(session.isObscured)")
        activePlayer?.pause()
        isVideoPlaying = false
        VaultForegroundAudioSession.deactivate()
    }

    private func handleAudioInterruption(_ notification: Notification) {
        guard isPlayingAudio else { return }
        guard let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        switch type {
        case .began:
            activePlayer?.pause()
            isVideoPlaying = false
        case .ended:
            let optionsValue = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            guard options.contains(.shouldResume),
                  session.isUnlocked,
                  session.route == .vault,
                  !session.isObscured else { return }
            VaultForegroundAudioSession.activate()
            activePlayer?.play()
            isVideoPlaying = true
        @unknown default:
            break
        }
    }

    private func toggleImmersive() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            isImmersive.toggle()
        }
    }

    private func previousItem() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            currentIndex = (currentIndex - 1 + items.count) % items.count
        }
    }

    private func nextItem() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            currentIndex = (currentIndex + 1) % items.count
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

    private func toggleHidden() async {
        let item = currentItem
        await onToggleHidden?(item)
        items[currentIndex].isHiddenFromLibrary.toggle()
    }
}
