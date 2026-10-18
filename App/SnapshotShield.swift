import SwiftUI
import UIKit

/// Covers the app in a dedicated window the instant iOS says we are resigning active,
/// which happens *before* the app-switcher snapshot is taken.
///
/// This deliberately lives in UIKit rather than being a SwiftUI overlay driven by
/// `scenePhase`: a SwiftUI state change lands a frame or two later and can animate, so iOS
/// is free to capture (and cache) a frame that still shows vault thumbnails.
@MainActor
final class SnapshotShield {
    static let shared = SnapshotShield()

    private var coverWindow: UIWindow?
    private var coverGlyph: UIImageView?
    private var observers: [NSObjectProtocol] = []
    private var isArmed = false
    /// Set once the vault has been on screen, so cached snapshots get purged even after
    /// auto-lock has already swapped the calculator back in.
    private var didShowSensitiveContent = false

    private weak var observedWindow: UIWindow?
    private var touchObserver: TouchObserver?
    /// Start of a touch that began inside the bottom edge band, if any.
    private var edgeTouchStart: CGPoint?
    private var isCoveredByGesture = false
    private var systemPromptIsActive = false

    var isCoverVisible: Bool {
        coverWindow?.isHidden == false
    }

    private init() {}

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default

        func observe(_ name: Notification.Name, _ handler: @escaping @MainActor () -> Void) -> NSObjectProtocol {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { handler() }
            }
        }

        // Both the app- and scene-level notifications are observed: this is a scene-based app,
        // and the scene callbacks are the ones guaranteed to fire per scene.
        observers = [
            observe(UIApplication.willResignActiveNotification) { [weak self] in self?.refreshCover() },
            observe(UIScene.willDeactivateNotification) { [weak self] in self?.refreshCover() },
            observe(UIApplication.didEnterBackgroundNotification) { [weak self] in
                self?.show(forced: true, reason: "app didEnterBackground")
                self?.purgeCachedSnapshots()
            },
            observe(UIScene.didEnterBackgroundNotification) { [weak self] in
                // Posted during the Picture in Picture return while the app stays active.
                // A real leave also posts the app-level notification above.
                guard UIApplication.shared.applicationState != .active else {
                    self?.refreshCover()
                    return
                }
                self?.show(forced: true, reason: "scene didEnterBackground")
            },
            observe(UIApplication.willEnterForegroundNotification) { [weak self] in self?.show() },
            observe(UIApplication.didBecomeActiveNotification) { [weak self] in
                self?.purgeCachedSnapshots()
                self?.hide()
            }
        ]

        prepareCoverWindow()
        attachTouchObserver()
    }

    /// Armed only while sensitive content is on screen; the calculator decoy is meant to be
    /// visible in the switcher, since that is the whole point of the disguise.
    func setArmed(_ armed: Bool) {
        isArmed = armed
        if armed {
            didShowSensitiveContent = true
            prepareCoverWindow()
            attachTouchObserver()
            if UIApplication.shared.applicationState != .active { show(forced: true, reason: "setArmed") }
        } else if UIApplication.shared.applicationState == .active {
            // Disarming while backgrounded (the auto-lock on entering background does exactly
            // this) must not uncover us: SwiftUI has not necessarily swapped the vault out yet,
            // and iOS can snapshot again before it does. The cover is dropped on didBecomeActive.
            hide()
        }
    }

    /// Built ahead of time and then only toggled. Creating a window, view controller and
    /// constraints at the moment iOS asks us to resign active is too slow — the capture can
    /// happen before that work has been rendered.
    private func prepareCoverWindow() {
        guard let scene = activeWindowScene() else { return }

        // Rebuild if the scene it was made for has gone away, otherwise it would never render.
        if let existing = coverWindow, existing.windowScene !== scene {
            existing.isHidden = true
            coverWindow = nil
        }
        guard coverWindow == nil else { return }

        let controller = UIViewController()
        let glyph = UIImageView(
            image: UIImage(
                systemName: "lock.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 34, weight: .light)
            )
        )
        glyph.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(glyph)
        NSLayoutConstraint.activate([
            glyph.centerXAnchor.constraint(equalTo: controller.view.centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor)
        ])

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.isUserInteractionEnabled = false
        window.rootViewController = controller
        window.isHidden = true
        // Lay the contents out now, while there is time to spare.
        window.frame = scene.coordinateSpace.bounds
        window.layoutIfNeeded()

        coverGlyph = glyph
        coverWindow = window
        applyCoverTheme()
    }

    private func applyCoverTheme() {
        let system: ColorScheme = coverWindow?.windowScene?.traitCollection.userInterfaceStyle == .light
            ? .light
            : .dark
        let appearance = AppAppearance(rawValue: UserDefaults.standard.string(forKey: AppearancePreferenceKey.appearance) ?? "") ?? .dark
        switch appearance {
        case .dark:
            coverWindow?.overrideUserInterfaceStyle = .dark
        case .light:
            coverWindow?.overrideUserInterfaceStyle = .light
        case .system:
            coverWindow?.overrideUserInterfaceStyle = .unspecified
        }
        let theme = CalcTheme.stored(system: appearance.resolvedColorScheme(system: system))
        let background = UIColor(theme.vaultBackground)
        coverWindow?.backgroundColor = background
        coverWindow?.rootViewController?.view.backgroundColor = background
        coverGlyph?.tintColor = UIColor(theme.vaultSecondary)
    }

    /// Picture in Picture and the Photos deletion confirmation both resign active without
    /// the user leaving. The cover stays up once the app is actually in the background.
    func setSystemPromptActive(_ active: Bool) {
        systemPromptIsActive = active
        refreshCover()
    }

    func refreshCover() {
        guard shouldShowCover else {
            if VaultPictureInPictureController.presence == .startingInApp
                || VaultPictureInPictureController.presence == .activeInApp
                || systemPromptIsActive {
                hide()
            }
            return
        }
        show()
    }

    private var shouldShowCover: Bool {
        VaultVideoOutput.shouldShowSnapshotCover(
            armed: isArmed,
            applicationIsActive: UIApplication.shared.applicationState == .active,
            applicationIsBackground: UIApplication.shared.applicationState == .background,
            pictureInPicturePresence: VaultPictureInPictureController.presence,
            systemPromptIsActive: systemPromptIsActive
        )
    }

    private func show(forced: Bool = false, reason: String = "policy") {
        if forced {
            guard isArmed else { return }
        } else {
            guard shouldShowCover else { return }
        }
        prepareCoverWindow()
        guard let window = coverWindow, window.isHidden else { return }
        VaultPictureInPictureController.log.info(
            "SnapshotShield.show forced=\(forced) reason=\(reason) appState=\(UIApplication.shared.applicationState.rawValue) presence=\(String(describing: VaultPictureInPictureController.presence))"
        )
        if forced, UIApplication.shared.applicationState == .active {
            // A forced cover while still active is a leave that may not happen, such as the
            // Picture in Picture return. didBecomeActive never fires in that case, so the
            // cover has to drop on its own once it is clear the app stayed.
            scheduleHideIfStillActive()
        }

        // Re-measured every time: the window was built once, but the media viewer and slideshow
        // rotate to landscape, and a stale portrait frame would leave the content exposed
        // down both sides of the cover.
        if let scene = window.windowScene {
            window.frame = scene.coordinateSpace.bounds
        }
        applyCoverTheme()
        window.isHidden = false
        window.layoutIfNeeded()
        // Push the covered frame to the render server synchronously. Without this the change is
        // only committed on the next run-loop turn, which may never come before iOS captures
        // and suspends us — the frame it grabs would still be the vault.
        CATransaction.flush()
    }

    func hide() {
        coverWindow?.isHidden = true
    }

    private func scheduleHideIfStillActive() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard UIApplication.shared.applicationState == .active else { return }
            guard !isCoveredByGesture else { return }
            hide()
        }
    }

    /// The app-switcher card is composited *during* the home/switcher swipe, which is before iOS
    /// tells us we are resigning active. Covering on the notification therefore always loses that
    /// race for a slow or diagonal swipe, and iOS keeps the uncovered frame it grabbed. Watching
    /// the touches directly is the only way to be covered before the capture happens.
    ///
    /// The home gesture delivers its first touches to the app before iOS claims them, which
    /// is enough to see where the swipe began.
    private func attachTouchObserver() {
        guard let scene = activeWindowScene() else { return }
        let candidates = scene.windows.filter { $0 !== coverWindow }
        guard let window = candidates.first(where: \.isKeyWindow) ?? candidates.first else { return }
        guard observedWindow !== window || touchObserver == nil else { return }

        if let existing = touchObserver { observedWindow?.removeGestureRecognizer(existing) }

        let observer = TouchObserver()
        observer.onBegan = { [weak self, weak window] point in
            guard let window else { return }
            self?.edgeTouchBegan(point, in: window)
        }
        observer.onMoved = { [weak self] point in self?.edgeTouchMoved(to: point) }
        observer.onEnded = { [weak self] in self?.edgeTouchEnded() }

        window.addGestureRecognizer(observer)
        touchObserver = observer
        observedWindow = window
    }

    /// Only touches starting hard against the bottom edge are candidates, so ordinary taps and
    /// scrolling higher up the screen never trigger a cover.
    private func edgeTouchBegan(_ point: CGPoint, in window: UIWindow) {
        guard isArmed else { return }
        let edgeBand: CGFloat = 24
        edgeTouchStart = point.y >= window.bounds.height - edgeBand ? point : nil
    }

    private func edgeTouchMoved(to point: CGPoint) {
        guard isArmed, !isCoveredByGesture, let start = edgeTouchStart else { return }
        // Any upward travel counts: the leaking gesture is diagonal, so requiring a mostly
        // vertical drag would miss it.
        guard start.y - point.y >= 12 else { return }
        isCoveredByGesture = true
        // The switcher snapshot is taken during this swipe, before background.
        // Picture in Picture does not make that frame safe to capture, and automatic
        // Picture in Picture still starts from under this cover once the scene resigns.
        show(forced: true, reason: "edge swipe")
    }

    private func edgeTouchEnded() {
        edgeTouchStart = nil
        guard isCoveredByGesture else { return }
        isCoveredByGesture = false

        // If the swipe actually left the app we stay covered, and the cover is dropped on
        // didBecomeActive. Only an abandoned swipe uncovers here, after giving iOS time to act.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard UIApplication.shared.applicationState == .active else { return }
            hide()
        }
    }

    /// iOS caches app-switcher snapshots inside our own container, keeps several per scene, and
    /// is free to redisplay an older one. That means a single leaked frame — or a snapshot from a
    /// build before this shield existed — can reappear in the switcher long afterwards, so the
    /// cache is cleared out whenever the vault has been on screen. iOS simply retakes what it needs.
    private func purgeCachedSnapshots() {
        guard didShowSensitiveContent else { return }

        let manager = FileManager.default
        guard let library = manager.urls(for: .libraryDirectory, in: .userDomainMask).first else { return }
        let snapshots = library.appending(path: "SplashBoard/Snapshots")
        guard let contents = try? manager.contentsOfDirectory(
            at: snapshots,
            includingPropertiesForKeys: nil
        ) else { return }

        // The directory itself is left in place so iOS can keep writing into it.
        for url in contents {
            try? manager.removeItem(at: url)
        }
    }

    private func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
    }
}

/// Reports touches without ever claiming them: the recognizer never leaves `.possible`, and the
/// delay/cancel flags are off, so every touch reaches SwiftUI exactly as it would have.
private final class TouchObserver: UIGestureRecognizer {
    var onBegan: ((CGPoint) -> Void)?
    var onMoved: ((CGPoint) -> Void)?
    var onEnded: (() -> Void)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    convenience init() {
        self.init(target: nil, action: nil)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let point = touches.first?.location(in: view) { onBegan?(point) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let point = touches.first?.location(in: view) { onMoved?(point) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        onEnded?()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        onEnded?()
    }
}
