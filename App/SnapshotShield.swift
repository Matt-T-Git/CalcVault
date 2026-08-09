import SwiftUI
import UIKit

/// Covers the app in a dedicated window the instant iOS says we are resigning active,
/// which happens *before* the app-switcher snapshot is taken.
///
/// This deliberately lives in UIKit rather than being a SwiftUI overlay driven by
/// `scenePhase`: a SwiftUI state change lands a frame or two later and can animate, so iOS
/// is free to capture (and cache) a frame that still shows vault thumbnails. iOS keeps more
/// than one snapshot per app and may show an older one when the switcher is re-entered,
/// which is why a late cover appears to work and then leaks later.
@MainActor
final class SnapshotShield {
    static let shared = SnapshotShield()

    private var coverWindow: UIWindow?
    private var observers: [NSObjectProtocol] = []
    private var isArmed = false

    private init() {}

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default

        func observe(_ name: Notification.Name, _ handler: @escaping @MainActor () -> Void) -> NSObjectProtocol {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { handler() }
            }
        }

        observers = [
            observe(UIApplication.willResignActiveNotification) { [weak self] in self?.show() },
            observe(UIApplication.didEnterBackgroundNotification) { [weak self] in self?.show() },
            observe(UIApplication.willEnterForegroundNotification) { [weak self] in self?.show() },
            observe(UIApplication.didBecomeActiveNotification) { [weak self] in self?.hide() }
        ]
    }

    /// Armed only while sensitive content is on screen; the calculator decoy is meant to be
    /// visible in the switcher, since that is the whole point of the disguise.
    func setArmed(_ armed: Bool) {
        isArmed = armed
        if armed {
            if UIApplication.shared.applicationState != .active { show() }
        } else if UIApplication.shared.applicationState == .active {
            // Disarming while backgrounded (the auto-lock on entering background does exactly
            // this) must not uncover us: SwiftUI has not necessarily swapped the vault out yet,
            // and iOS can snapshot again before it does. The cover is dropped on didBecomeActive.
            hide()
        }
    }

    private func show() {
        guard isArmed, coverWindow == nil else { return }
        guard let scene = activeWindowScene() else { return }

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
        // Not `makeKeyAndVisible`: the cover must never steal key-window status.
        window.isHidden = false

        // Render synchronously so the very first frame iOS captures is already covered.
        window.layoutIfNeeded()
        coverWindow = window
    }

    private func hide() {
        coverWindow?.isHidden = true
        coverWindow = nil
    }

    private func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
    }
}
