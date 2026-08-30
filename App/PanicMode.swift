import SwiftUI
import UIKit
import CoreMotion

extension Notification.Name {
    static let vaultDidLock = Notification.Name("Calc.vaultDidLock")
}

enum PanicTrigger: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case flick
    case flip

    var id: String { rawValue }

    var title: String {
        switch self {
        case .flick: "Flick"
        case .flip: "Flip"
        }
    }

    var systemImage: String {
        switch self {
        case .flick: "hand.point.right"
        case .flip: "arrow.up.and.down.circle"
        }
    }
}

enum PanicDestination: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case calculator
    case safari
    case maps
    case music
    case weather

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calculator: "Calculator decoy"
        case .safari: "Safari / browser"
        case .maps: "Maps"
        case .music: "Music"
        case .weather: "Weather"
        }
    }

    var systemImage: String {
        switch self {
        case .calculator: "plus.forwardslash.minus"
        case .safari: "safari"
        case .maps: "map"
        case .music: "music.note"
        case .weather: "cloud.sun"
        }
    }

    @MainActor
    func openOrFallback() {
        let url: URL? = switch self {
        case .calculator:
            nil
        case .safari:
            URL(string: "https://www.apple.com")
        case .maps:
            URL(string: "maps://")
        case .music:
            URL(string: "music://")
        case .weather:
            // Weather has no officially documented public URL scheme. This is supported
            // by current iOS versions on a best-effort basis; the calculator remains visible
            // if the scheme is unavailable.
            URL(string: "weather://")
        }

        guard let url else { return }
        UIApplication.shared.open(url, options: [:]) { success in
            if !success {
                // The calculator decoy is already visible, so failure is safely contained.
            }
        }
    }
}

@MainActor
final class PanicModeController: NSObject {
    var onTrigger: (() -> Void)?

    private var enabled = false
    private var triggers: Set<PanicTrigger> = []
    private let motionManager = CMMotionManager()
    private var isMotionMonitoring = false
    private var flipStartedAt: Date?
    private var cooldownUntil = Date.distantPast
    private var orientationObserver: NSObjectProtocol?

    func update(enabled: Bool, triggers: Set<PanicTrigger>) {
        self.enabled = enabled
        self.triggers = triggers

        if enabled {
            if triggers.contains(.flip) {
                startOrientationMonitoring()
            } else {
                stopOrientationMonitoring()
            }
            updateMotionMonitoring()
        } else {
            stopOrientationMonitoring()
            stopMotionMonitoring()
        }
    }

    func stop() {
        enabled = false
        stopOrientationMonitoring()
        stopMotionMonitoring()
    }

    private func trigger(_ trigger: PanicTrigger) {
        guard enabled, triggers.contains(trigger), Date() >= cooldownUntil else { return }
        cooldownUntil = Date().addingTimeInterval(1.5)
        Haptics.warning()
        onTrigger?()
    }

    private func startOrientationMonitoring() {
        guard orientationObserver == nil else { return }

        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        orientationObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                self?.orientationDidChange(notification)
            }
        }
    }

    private func stopOrientationMonitoring() {
        if let orientationObserver {
            NotificationCenter.default.removeObserver(orientationObserver)
            self.orientationObserver = nil
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
        }
        flipStartedAt = nil
    }

    private func orientationDidChange(_ notification: Notification) {
        let orientation = UIDevice.current.orientation
        if orientation == .portraitUpsideDown {
            flipStartedAt = Date()
            return
        }

        guard orientation == .portrait, let startedAt = flipStartedAt else { return }
        flipStartedAt = nil
        guard Date().timeIntervalSince(startedAt) <= 1.25 else { return }
        trigger(.flip)
    }

    private func updateMotionMonitoring() {
        guard enabled, triggers.contains(.flick), motionManager.isDeviceMotionAvailable else {
            stopMotionMonitoring()
            return
        }

        guard !isMotionMonitoring else { return }
        motionManager.deviceMotionUpdateInterval = 0.05
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let acceleration = motion?.userAcceleration else { return }
            let magnitude = sqrt(
                acceleration.x * acceleration.x
                    + acceleration.y * acceleration.y
                    + acceleration.z * acceleration.z
            )
            guard magnitude >= 2.4 else { return }
            self?.trigger(.flick)
        }
        isMotionMonitoring = true
    }

    private func stopMotionMonitoring() {
        guard isMotionMonitoring else { return }
        motionManager.stopDeviceMotionUpdates()
        isMotionMonitoring = false
    }

    deinit {
        if let orientationObserver {
            NotificationCenter.default.removeObserver(orientationObserver)
        }
        motionManager.stopDeviceMotionUpdates()
    }
}
