import SwiftUI
import UIKit
import CoreMotion

extension Notification.Name {
    static let vaultDidLock = Notification.Name("Calc.vaultDidLock")
}

enum PanicTrigger: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case shake
    case faceDown
    case flick
    case flip

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shake: String(localized: "Shake")
        case .faceDown: String(localized: "Face-down hold")
        case .flick: String(localized: "Flick")
        case .flip: String(localized: "Face-down and back")
        }
    }

    var systemImage: String {
        switch self {
        case .shake: "iphone.gen3.motion"
        case .faceDown: "iphone.gen3"
        case .flick: "hand.point.right"
        case .flip: "arrow.triangle.2.circlepath"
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
        case .calculator: String(localized: "Calculator decoy")
        case .safari: String(localized: "Safari / browser")
        case .maps: String(localized: "Maps")
        case .music: String(localized: "Music")
        case .weather: String(localized: "Weather")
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
    private lazy var motionManager = CMMotionManager()
    private var isMotionMonitoring = false
    private var faceDownStartedAt: Date?
    private var cooldownUntil = Date.distantPast
    private var orientationObserver: NSObjectProtocol?

    func update(enabled: Bool, triggers: Set<PanicTrigger>) {
        self.enabled = enabled
        self.triggers = triggers

        if enabled {
            if triggers.contains(.faceDown) || triggers.contains(.flip) {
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

    func handleShake() {
        trigger(.shake)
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
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.orientationDidChange()
            }
        }
    }

    private func stopOrientationMonitoring() {
        if let orientationObserver {
            NotificationCenter.default.removeObserver(orientationObserver)
            self.orientationObserver = nil
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
        }
        faceDownTask?.cancel()
        faceDownTask = nil
        lastFaceDown = false
        faceDownStartedAt = nil
    }

    private var lastFaceDown = false
    private var faceDownTask: Task<Void, Never>?

    private func orientationDidChange() {
        let orientation = UIDevice.current.orientation

        let isFaceDown = orientation == .faceDown
        if isFaceDown != lastFaceDown {
            lastFaceDown = isFaceDown
            faceDownTask?.cancel()
            if isFaceDown, (triggers.contains(.faceDown) || triggers.contains(.flip)) {
                faceDownStartedAt = Date()
                if triggers.contains(.faceDown) {
                    faceDownTask = Task { [weak self] in
                        // Keep this longer than the face-down-and-back window so a quick
                        // movement is classified as the latter rather than both triggers.
                        try? await Task.sleep(for: .milliseconds(1500))
                        guard !Task.isCancelled else { return }
                        guard UIDevice.current.orientation == .faceDown else { return }
                        self?.trigger(.faceDown)
                    }
                }
            } else {
                faceDownTask = nil
            }
        }

        if isFaceDown {
            return
        }

        guard orientation == .faceUp, let startedAt = faceDownStartedAt else { return }
        faceDownStartedAt = nil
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

    isolated deinit {
        stop()
    }
}

struct ShakeCaptureView: UIViewRepresentable {
    let onShake: () -> Void

    func makeUIView(context: Context) -> ShakeResponderView {
        let view = ShakeResponderView()
        view.onShake = onShake
        return view
    }

    func updateUIView(_ uiView: ShakeResponderView, context: Context) {
        uiView.onShake = onShake
        uiView.claimShakeResponderIfNeeded()
    }
}

final class ShakeResponderView: UIView {
    var onShake: (() -> Void)?

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        claimShakeResponderIfNeeded()
    }

    /// Shake needs first responder, but Settings code fields also do. Reclaiming
    /// on every SwiftUI refresh steals the keyboard as soon as someone types.
    func claimShakeResponderIfNeeded() {
        guard window != nil else { return }
        if isFirstResponder { return }
        if Self.hasOtherFirstResponder(besides: self) { return }
        becomeFirstResponder()
    }

    private static func hasOtherFirstResponder(besides excluded: UIView) -> Bool {
        let windows = excluded.window?.windowScene?.windows ?? []
        return windows.contains { hasFirstResponder(in: $0, besides: excluded) }
    }

    private static func hasFirstResponder(in view: UIView, besides excluded: UIView) -> Bool {
        if view !== excluded, view.isFirstResponder { return true }
        return view.subviews.contains { hasFirstResponder(in: $0, besides: excluded) }
    }

    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            onShake?()
        }
        super.motionEnded(motion, with: event)
    }
}
