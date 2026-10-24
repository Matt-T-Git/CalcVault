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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var items: [VaultItem]
    @State private var currentIndex: Int
    @State private var showInfo = false
    @State private var showEdit = false
    @State private var favoriteIDs: Set<UUID>
    @State private var isImmersive = false
    @State private var reloadToken = UUID()
    @State private var activePlayer: AVPlayer?
    @State private var transport: PlaybackTransport?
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
    /// Nested chrome menus bump this; auto-hide waits until it returns to zero.
    @State private var openChromeMenuCount = 0
    @State private var documentEdits = DocumentEditGate()
    @State private var showDiscardEdits = false
    private var pictureInPicture: VaultPictureInPictureController { .shared }

    private var isChromeMenuPresented: Bool {
        openChromeMenuCount > 0
    }

    /// Restarting the auto-hide countdown is driven entirely by these flags: pausing, scrubbing,
    /// opening a level slider or revealing the chrome all change one of them.
    private struct AutoHideKey: Hashable {
        let isImmersive: Bool
        let isVideoPlaying: Bool
        let slidersOpen: Bool
        let menuPresented: Bool
        /// Bumped by controls that change none of the above, such as skipping.
        let interactionToken: UUID
    }

    /// Keyed on the levels too, so each adjustment restarts the sliders' own countdown.
    private struct LevelHideKey: Hashable {
        let showVolume: Bool
        let showBrightness: Bool
        let volume: Float
        let brightness: Float
        let menuPresented: Bool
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

    /// Nil for the update between a player change and its transport task restarting, so the
    /// chrome never drives a player that has already left.
    private var activeTransport: PlaybackTransport? {
        guard let transport, transport.player === activePlayer else { return nil }
        return transport
    }

    private var isVideoPlaying: Bool {
        activeTransport?.isPlaying ?? false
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
        // Page TabView keeps a residual safe-area inset on its UIScrollView even when SwiftUI
        // ignores the safe area (a few points under the island / above the home indicator).
        // Size to the window, wrap in a horizontal ScrollView (layout break for that bug),
        // and zero the scroll view's content-inset adjustment.
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Color.black

                ScrollView(.horizontal) {
                    TabView(selection: $currentIndex) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            mediaPage(item: item, index: index)
                                .frame(width: size.width, height: size.height)
                                .tag(index)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    // Pan-while-zoomed would otherwise steal horizontal page swipes.
                    .scrollDisabled(isPageZoomed)
                    .contentMargins(.zero, for: .scrollContent)
                    .frame(width: size.width, height: size.height)
                }
                .scrollDisabled(true)
                .scrollIndicators(.hidden)
                .frame(width: size.width, height: size.height)
                .background(PageTabSafeAreaFix())
            }
            .frame(width: size.width, height: size.height)
            .onAppear { isLandscape = size.width > size.height }
            .onChange(of: size) { _, newSize in
                isLandscape = newSize.width > newSize.height
            }
        }
        .ignoresSafeArea()
        // Chrome is drawn rather than using a navigation bar: hiding a real bar changes the safe
        // area, which resized the video mid-animation.
        .overlay {
            MediaChrome(
                isVisible: !isImmersive,
                header: MediaChrome.Header(
                    title: currentItem.displayName,
                    position: ItemPosition(index: currentIndex, count: items.count)
                ),
                controls: chromeControls,
                transport: activeTransport,
                isLandscape: isLandscape,
                onInteraction: { chromeInteractionToken = UUID() },
                onMenuPresentationChange: { presented in
                    if presented {
                        openChromeMenuCount += 1
                    } else {
                        openChromeMenuCount = max(0, openChromeMenuCount - 1)
                    }
                }
            )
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
        // Changing player or leaving the viewer cancels the task, and cancellation removes
        // the transport's observers.
        .task(id: activePlayer.map(ObjectIdentifier.init)) {
            guard let activePlayer else {
                transport = nil
                return
            }
            let next = PlaybackTransport(player: activePlayer)
            transport = next
            await next.run()
        }
        .task(
            id: AutoHideKey(
                isImmersive: isImmersive,
                isVideoPlaying: isVideoPlaying,
                slidersOpen: showVolume || showBrightness,
                menuPresented: isChromeMenuPresented,
                interactionToken: chromeInteractionToken
            )
        ) {
            guard !isImmersive, isVideoPlaying, !showVolume, !showBrightness,
                  !isChromeMenuPresented,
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
                brightness: brightness,
                menuPresented: isChromeMenuPresented
            )
        ) {
            guard showVolume || showBrightness, !isChromeMenuPresented else { return }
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
            openChromeMenuCount = 0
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
            // Keep the player at full level so the slider is the hardware volume, not a second attenuator.
            activePlayer?.volume = 1
            SystemVolume.setLevel(level)
        }
        .onChange(of: activePlayer) { _, player in
            player?.volume = 1
            // A page that finishes decrypting after it became the current one publishes its
            // player late, so starting playback here covers that ordering too.
            if let player {
                if videoLeavesTheApp {
                    VaultForegroundAudioSession.activate(forVideo: true)
                }
                player.playImmediately(atRate: 1)
            } else if !pictureInPicture.holdsPlayback {
                pictureInPicture.stop()
            }
        }
        .onChange(of: brightness) { _, level in
            UIScreen.main.brightness = CGFloat(level)
        }
        // Own chrome replaces the status bar and home indicator, so the video can use the full
        // landscape width instead of leaving bars beside the island and the dock edge.
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            OrientationLock.allowLandscape()
            volume = SystemVolume.level
            // Brightness is a device-wide setting, so the original level is put back on exit.
            let current = UIScreen.main.brightness
            systemBrightness = current
            brightness = Float(current)
        }
        .onReceive(
            AVAudioSession.sharedInstance().publisher(for: \.outputVolume)
        ) { level in
            if abs(level - volume) > 0.004 {
                volume = level
            }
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

    private var chromeControls: [ChromeControl] {
        var controls: [ChromeControl] = [
            .action(
                id: .close,
                slot: .dismiss,
                title: String(localized: "Close"),
                systemImage: "xmark"
            ) {
                requestClose()
            },
            .menu(
                id: .options,
                slot: .item,
                title: String(localized: "Item options"),
                systemImage: "ellipsis",
                sections: itemMenuSections
            ),
        ]
        guard activeTransport != nil else { return controls }

        if !isPlayingAudio {
            controls.append(
                .toggle(
                    id: .brightness,
                    slot: .adjustments,
                    title: String(localized: "Brightness"),
                    systemImage: "sun.max.fill",
                    isOn: showBrightness,
                    accessibilityValue: showBrightness
                        ? String(localized: "Shown")
                        : String(localized: "Hidden"),
                    reveals: LevelPanel(
                        edge: .leading,
                        value: $brightness,
                        icon: "sun.max.fill",
                        zeroIcon: "sun.min.fill"
                    )
                ) {
                    showBrightness.toggle()
                }
            )
        }
        controls.append(
            .toggle(
                id: .volume,
                slot: .adjustments,
                title: String(localized: "Volume"),
                systemImage: volumeIcon,
                isOn: showVolume,
                accessibilityValue: String(localized: "\(Int(volume * 100)) percent"),
                reveals: LevelPanel(
                    edge: .trailing,
                    value: $volume,
                    icon: "speaker.wave.2.fill",
                    zeroIcon: "speaker.slash.fill"
                )
            ) {
                showVolume.toggle()
            }
        )
        if !isPlayingAudio {
            controls.append(
                .toggle(
                    id: .fitFill,
                    slot: .adjustments,
                    title: videoFillsScreen
                        ? String(localized: "Fit Video to Screen")
                        : String(localized: "Fill Screen"),
                    systemImage: videoFillsScreen
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right",
                    isOn: videoFillsScreen,
                    accessibilityValue: videoFillsScreen
                        ? String(localized: "Fill")
                        : String(localized: "Fit")
                ) {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        videoFillsScreen.toggle()
                    }
                }
            )
        }
        if showsPictureInPictureButton {
            controls.append(
                .toggle(
                    id: .pictureInPicture,
                    slot: .output,
                    title: String(localized: "Picture in Picture"),
                    systemImage: pictureInPicture.isActive ? "pip.exit" : "pip.enter",
                    isOn: pictureInPicture.isActive,
                    isEnabled: pictureInPicture.isActive || pictureInPicture.canStart,
                    accessibilityValue: pictureInPicture.isActive
                        ? String(localized: "On")
                        : String(localized: "Off")
                ) {
                    pictureInPicture.toggle()
                }
            )
        }
        if showsAirPlayButton {
            controls.append(.airPlay())
        }
        return controls
    }

    private var itemMenuSections: [ChromeMenuSection] {
        var fileActions = [
            ChromeMenuEntry(
                title: isCurrentFavorite ? String(localized: "Unfavourite") : String(localized: "Favourite"),
                systemImage: isCurrentFavorite ? "star.slash" : "star",
                action: { Task { await toggleFavorite() } }
            ),
            ChromeMenuEntry(
                title: String(localized: "Rename"),
                systemImage: "pencil",
                action: { onRename?(currentItem) }
            ),
            ChromeMenuEntry(
                title: String(localized: "Move to…"),
                systemImage: "folder",
                action: { onMove?(currentItem) }
            ),
        ]
        if currentItem.folderID != nil {
            fileActions.append(
                ChromeMenuEntry(
                    title: currentItem.isHiddenFromLibrary
                        ? String(localized: "Show in All")
                        : String(localized: "Hide from All"),
                    systemImage: currentItem.isHiddenFromLibrary ? "eye" : "eye.slash",
                    action: { Task { await toggleHidden() } }
                )
            )
        }

        var shareActions = [
            ChromeMenuEntry(
                title: String(localized: "Share…"),
                systemImage: "square.and.arrow.up",
                action: { onShare?(currentItem) }
            ),
        ]
        if currentItem.mediaType.supportsPhotos {
            shareActions.append(
                ChromeMenuEntry(
                    title: String(localized: "Save to Photos"),
                    systemImage: "square.and.arrow.down",
                    action: { onSaveToPhotos?(currentItem) }
                )
            )
        }
        if currentItem.mediaType == .image {
            shareActions.append(
                ChromeMenuEntry(
                    title: String(localized: "Copy"),
                    systemImage: "doc.on.doc",
                    action: {
                        let item = currentItem
                        Task { await onCopy?(item) }
                    }
                )
            )
        }

        var infoActions = [
            ChromeMenuEntry(
                title: String(localized: "Info"),
                systemImage: "info.circle",
                action: { showInfo = true }
            ),
        ]
        if currentItem.mediaType == .image {
            infoActions.append(
                ChromeMenuEntry(
                    title: String(localized: "Edit"),
                    systemImage: "crop.rotate",
                    action: { showEdit = true }
                )
            )
        }

        return [
            ChromeMenuSection(entries: fileActions),
            ChromeMenuSection(entries: shareActions),
            ChromeMenuSection(entries: infoActions),
        ]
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
        VaultForegroundAudioSession.deactivate()
    }

    private func stopForegroundAudio() {
        VaultPictureInPictureController.log.info("MediaViewer.stopForegroundAudio obscured=\(session.isObscured)")
        activePlayer?.pause()
        VaultForegroundAudioSession.deactivate()
    }

    private func handleAudioInterruption(_ notification: Notification) {
        guard isPlayingAudio else { return }
        guard let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        switch type {
        case .began:
            activePlayer?.pause()
        case .ended:
            let optionsValue = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            guard options.contains(.shouldResume),
                  session.isUnlocked,
                  session.route == .vault,
                  !session.isObscured else { return }
            VaultForegroundAudioSession.activate()
            activePlayer?.play()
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

/// Page `TabView` hosts a `UIScrollView` that keeps applying safe-area content insets even
/// when SwiftUI has ignored them. Zero that adjustment on the nearby scroll views so the
/// media layer can sit flush with the screen edges.
private struct PageTabSafeAreaFix: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        (uiView as? ProbeView)?.stripInsets()
    }

    private final class ProbeView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            stripInsets()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            stripInsets()
        }

        func stripInsets() {
            // Background probes sit beside the pager, so climb to a shared ancestor and
            // then walk down to the page TabView's UIScrollView. Stop before the window so
            // unrelated scroll views elsewhere in the scene are left alone.
            var ancestor: UIView? = self
            for _ in 0..<10 {
                guard let current = ancestor?.superview, !(current is UIWindow) else { return }
                ancestor = current
                strip(in: current, depth: 0)
            }
        }

        private func strip(in view: UIView, depth: Int) {
            guard depth < 8 else { return }
            if let scrollView = view as? UIScrollView {
                scrollView.contentInsetAdjustmentBehavior = .never
                if scrollView.contentInset != .zero {
                    scrollView.contentInset = .zero
                }
            }
            for child in view.subviews {
                strip(in: child, depth: depth + 1)
            }
        }
    }
}
