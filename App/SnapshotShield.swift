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
    private var observers: [NSObjectProtocol] = []
    private var isArmed = false
    /// Set once the vault has been on screen, so cached snapshots get purged even after
    /// auto-lock has already swapped the calculator back in.
    private var didShowSensitiveContent = false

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
            observe(UIApplication.willResignActiveNotification) { [weak self] in self?.show() },
            observe(UIScene.willDeactivateNotification) { [weak self] in self?.show() },
            observe(UIApplication.didEnterBackgroundNotification) { [weak self] in
                self?.show()
                self?.purgeCachedSnapshots()
            },
            observe(UIScene.didEnterBackgroundNotification) { [weak self] in self?.show() },
            observe(UIApplication.willEnterForegroundNotification) { [weak self] in self?.show() },
            observe(UIApplication.didBecomeActiveNotification) { [weak self] in
                self?.purgeCachedSnapshots()
                self?.hide()
            }
        ]

        prepareCoverWindow()
    }

    /// Armed only while sensitive content is on screen; the calculator decoy is meant to be
    /// visible in the switcher, since that is the whole point of the disguise.
    func setArmed(_ armed: Bool) {
        isArmed = armed
        if armed {
            didShowSensitiveContent = true
            prepareCoverWindow()
            if UIApplication.shared.applicationState != .active { show() }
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
        controller.view.backgroundColor = UIColor(CalcTheme.vaultBackground)

        let glyph = UIImageView(
            image: UIImage(
                systemName: "lock.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 34, weight: .light)
            )
        )
        glyph.tintColor = UIColor(CalcTheme.vaultSecondary)
        glyph.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(glyph)
        NSLayoutConstraint.activate([
            glyph.centerXAnchor.constraint(equalTo: controller.view.centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor)
        ])

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.isUserInteractionEnabled = false
        window.backgroundColor = UIColor(CalcTheme.vaultBackground)
        window.rootViewController = controller
        window.isHidden = true
        // Lay the contents out now, while there is time to spare.
        window.frame = scene.coordinateSpace.bounds
        window.layoutIfNeeded()

        coverWindow = window
    }

    private func show() {
        guard isArmed else { return }
        prepareCoverWindow()
        guard let window = coverWindow, window.isHidden else { return }

        // Re-measured every time: the window was built once, but the media viewer and slideshow
        // rotate to landscape, and a stale portrait frame would leave the content exposed
        // down both sides of the cover.
        if let scene = window.windowScene {
            window.frame = scene.coordinateSpace.bounds
        }
        window.isHidden = false
        window.layoutIfNeeded()
        // Push the covered frame to the render server synchronously. Without this the change is
        // only committed on the next run-loop turn, which may never come before iOS captures
        // and suspends us — the frame it grabs would still be the vault.
        CATransaction.flush()
    }

    private func hide() {
        coverWindow?.isHidden = true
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
