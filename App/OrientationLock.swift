import UIKit

/// Keeps the calculator / vault grid in portrait, and opens landscape only while
/// a full-screen media viewer or slideshow is on screen.
@MainActor
enum OrientationLock {
    private(set) static var mask: UIInterfaceOrientationMask = .portrait
    private static var landscapeClients = 0

    static func allowLandscape() {
        landscapeClients += 1
        mask = .allButUpsideDown
        refreshSupportedOrientations()
    }

    static func lockPortrait() {
        landscapeClients = max(0, landscapeClients - 1)
        guard landscapeClients == 0 else { return }

        mask = .portrait
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first else { return }

        scene.requestGeometryUpdate(
            .iOS(interfaceOrientations: .portrait),
            errorHandler: ignoreGeometryUpdateError
        )
        refreshSupportedOrientations()
    }

    /// UIKit invokes this on a background queue when Picture in Picture rejects the
    /// portrait request. A closure formed in `lockPortrait` is main-actor isolated and traps.
    private nonisolated static func ignoreGeometryUpdateError(_ error: Error?) {}

    private static func refreshSupportedOrientations() {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .forEach { scene in
                scene.windows.forEach { window in
                    window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                }
            }
    }
}

final class CalcAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { OrientationLock.mask }
    }
}
