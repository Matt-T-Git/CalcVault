import CoreMotion
import SwiftUI
import UIKit

enum TiltHideStyle: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case black
    case gradientBlur

    var id: String { rawValue }

    var title: String {
        switch self {
        case .black: String(localized: "Black Screen")
        case .gradientBlur: String(localized: "Gradient Blur")
        }
    }
}

enum TiltHideCommand: Equatable, Sendable {
    case follow
    case hidden
    case shown
}

enum TiltHideEdge: Equatable, Sendable {
    case leading
    case trailing
}

struct TiltHideCoverage: Equatable, Sendable {
    var progress: Double
    var edge: TiltHideEdge

    static let uncovered = TiltHideCoverage(progress: 0, edge: .leading)

    var isFullyCovered: Bool { progress >= 1 }
}

struct TiltHideTrack: Equatable, Sendable {
    var covered = false
    var edge: TiltHideEdge = .leading
    /// After the cover lifts, the phone must pass through upright before another tilt can cover again.
    var needsSettle = false
}

enum TiltHideMath {
    /// Sideways gravity that starts the cover. Ordinary holding stays below this.
    static let engage = 0.32
    /// Once the cover is on, it stays until the phone returns below this.
    static let release = 0.15

    /// `sidewaysGravity` is already in interface space. Positive means the right side is down.
    /// Past the trigger the cover is fully on. The sweep itself is animated by the view.
    static func coverage(
        sidewaysGravity: Double,
        currentlyCovered: Bool = false,
        currentEdge: TiltHideEdge = .leading
    ) -> TiltHideCoverage {
        let magnitude = abs(sidewaysGravity)
        let covered = currentlyCovered ? magnitude >= release : magnitude >= engage
        let edge: TiltHideEdge = currentlyCovered
            ? currentEdge
            : (sidewaysGravity >= 0 ? .leading : .trailing)
        return TiltHideCoverage(progress: covered ? 1 : 0, edge: edge)
    }

    /// Advances the cover latch. The entry edge stays put until the phone has settled upright.
    static func step(sidewaysGravity: Double, track: TiltHideTrack) -> (coverage: TiltHideCoverage, track: TiltHideTrack) {
        var track = track
        let magnitude = abs(sidewaysGravity)
        if track.needsSettle {
            guard magnitude < release else {
                return (TiltHideCoverage(progress: 0, edge: track.edge), track)
            }
            track.needsSettle = false
        }

        let covered = track.covered ? magnitude >= release : magnitude >= engage
        guard covered != track.covered else {
            return (TiltHideCoverage(progress: covered ? 1 : 0, edge: track.edge), track)
        }

        if covered {
            track.edge = sidewaysGravity >= 0 ? .leading : .trailing
            track.covered = true
        } else {
            track.covered = false
            track.needsSettle = true
        }
        return (TiltHideCoverage(progress: track.covered ? 1 : 0, edge: track.edge), track)
    }

    /// Converts device-frame gravity into the sideways component of the current interface.
    static func interfaceSideways(
        gravityX: Double,
        gravityY: Double,
        orientation: UIInterfaceOrientation
    ) -> Double {
        switch orientation {
        case .portraitUpsideDown:
            return -gravityX
        case .landscapeLeft:
            return -gravityY
        case .landscapeRight:
            return gravityY
        default:
            return gravityX
        }
    }
}

@MainActor
final class TiltHideController {
    var onCoverage: ((TiltHideCoverage) -> Void)?

    private var enabled = false
    private var track = TiltHideTrack()
    private var lastEmitted: TiltHideCoverage?
    private lazy var motionManager = CMMotionManager()
    private var isMonitoring = false

    func update(enabled: Bool) {
        self.enabled = enabled
        if enabled {
            startMonitoring()
        } else {
            track = TiltHideTrack()
            lastEmitted = nil
            stopMonitoring()
        }
    }

    func stop() {
        enabled = false
        stopMonitoring()
    }

    private func startMonitoring() {
        guard enabled, motionManager.isDeviceMotionAvailable, !isMonitoring else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let gravity = motion?.gravity else { return }
            let x = gravity.x
            let y = gravity.y
            MainActor.assumeIsolated {
                self?.ingest(gravityX: x, gravityY: y)
            }
        }
        isMonitoring = true
    }

    private func stopMonitoring() {
        guard isMonitoring else { return }
        motionManager.stopDeviceMotionUpdates()
        isMonitoring = false
    }

    private func ingest(gravityX: Double, gravityY: Double) {
        guard enabled else { return }
        let sideways = TiltHideMath.interfaceSideways(
            gravityX: gravityX,
            gravityY: gravityY,
            orientation: Self.interfaceOrientation()
        )
        let stepped = TiltHideMath.step(sidewaysGravity: sideways, track: track)
        track = stepped.track
        guard stepped.coverage != lastEmitted else { return }
        lastEmitted = stepped.coverage
        onCoverage?(stepped.coverage)
    }

    private static func interfaceOrientation() -> UIInterfaceOrientation {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard let scene else { return .portrait }
        if #available(iOS 26.0, *) {
            return scene.effectiveGeometry.interfaceOrientation
        }
        return scene.interfaceOrientation
    }

    isolated deinit {
        stop()
    }
}

struct TiltHideCover: View {
    let style: TiltHideStyle
    var progress: Double
    let edge: TiltHideEdge
    let isSettled: Bool
    let onShow: () -> Void

    var body: some View {
        coverFill
            .mask(
                TiltHideSweepMask(
                    progress: progress,
                    entersFromLeading: edge == .leading,
                    feather: style == .black ? 0.05 : 0.16
                )
            )
            .ignoresSafeArea()
            .allowsHitTesting(isSettled)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Screen hidden")
            .accessibilityAddTraits(.isModal)
            .accessibilityHidden(!isSettled)
            .accessibilityAction(named: "Show screen", enabled: isSettled) {
                onShow()
            }
    }

    @ViewBuilder
    private var coverFill: some View {
        switch style {
        case .black:
            Color.black
        case .gradientBlur:
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.38))
        }
    }

}

@Animatable
private struct TiltHideSweepMask: View {
    var progress: Double
    @AnimatableIgnored var entersFromLeading: Bool
    @AnimatableIgnored var feather: Double

    var body: some View {
        let fadeEnd = min(1, max(0, progress))
        let band = fadeEnd >= 1 ? 0 : feather
        let solidEnd = max(0, fadeEnd - band)
        LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: solidEnd),
                .init(color: fadeEnd >= 1 ? .black : .clear, location: fadeEnd),
                .init(color: fadeEnd >= 1 ? .black : .clear, location: 1)
            ],
            startPoint: entersFromLeading ? .leading : .trailing,
            endPoint: entersFromLeading ? .trailing : .leading
        )
    }
}
