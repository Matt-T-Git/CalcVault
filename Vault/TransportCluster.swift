import SwiftUI

/// Skip back, play or pause, and skip forward as three glass circles on the picture.
///
/// The skip badge is an overlay on the button that caused it, so it follows that button
/// through right-to-left layouts and Dynamic Type without a computed offset. `MediaChrome`
/// is the only intended host.
struct TransportCluster: View {
    private static let playBase: CGFloat = 84
    private static let skipBase: CGFloat = 64

    let transport: PlaybackTransport
    let onInteraction: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var playSide = Self.playBase
    @ScaledMetric(relativeTo: .title2) private var skipSide = Self.skipBase

    var body: some View {
        VaultGlassGroup(spacing: 12) {
            HStack(spacing: 36) {
                skipButton(.back)
                playButton
                skipButton(.forward)
            }
        }
        .labelStyle(.iconOnly)
        .animation(
            reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.24, dampingFraction: 0.76),
            value: transport.skipBurst
        )
        .sensoryFeedback(.impact(weight: .light), trigger: transport.skipTaps)
    }

    /// Capped so accessibility sizes do not push the skip buttons off a portrait screen.
    private var playDiameter: CGFloat { min(playSide, Self.playBase * 1.4) }
    private var skipDiameter: CGFloat { min(skipSide, Self.skipBase * 1.4) }

    private var playButton: some View {
        Button(
            transport.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
            systemImage: transport.isPlaying ? "pause.fill" : "play.fill"
        ) {
            onInteraction()
            transport.togglePlayback()
        }
        .font(.system(size: playDiameter * 0.42, weight: .semibold))
        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace.downUp))
        .animation(reduceMotion ? nil : .snappy, value: transport.isPlaying)
        .buttonStyle(VaultGlassButtonStyle(role: .standalone))
        .frame(width: playDiameter, height: playDiameter)
        .accessibilityIdentifier(PlaybackControlID.playPause.rawValue)
    }

    private func skipButton(_ direction: SkipDirection) -> some View {
        let interval = PlaybackTransport.skipInterval
        let title = direction == .forward
            ? String(localized: "Skip forward \(interval.rawValue) seconds")
            : String(localized: "Skip back \(interval.rawValue) seconds")
        let rotation: RotateSymbolEffect = direction == .forward
            ? .rotate.clockwise.byLayer
            : .rotate.counterClockwise.byLayer
        return Button(title, systemImage: interval.symbol(direction)) {
            onInteraction()
            transport.skip(direction)
        }
        .font(.system(size: skipDiameter * 0.42, weight: .semibold))
        .symbolEffect(rotation, value: transport.skipTaps[direction, default: 0])
        .symbolEffectsRemoved(reduceMotion)
        .buttonStyle(VaultGlassButtonStyle(role: .standalone))
        .frame(width: skipDiameter, height: skipDiameter)
        .overlay(alignment: .top) {
            if let burst = transport.skipBurst, burst.direction == direction {
                SkipBadge(totalSeconds: burst.totalSeconds)
                    .alignmentGuide(.top) { $0[.bottom] + 10 }
                    .transition(reduceMotion ? .opacity : .offset(y: 14).combined(with: .opacity))
            }
        }
        .accessibilityIdentifier(
            direction == .forward ? PlaybackControlID.skipForward.rawValue : PlaybackControlID.skipBack.rawValue
        )
    }
}

/// "+30s" or "−20s" on a small glass capsule. Hidden from VoiceOver, which hears the new
/// position through the timeline's value instead.
private struct SkipBadge: View {
    let totalSeconds: Int

    var body: some View {
        Text(text)
            .font(.headline.bold())
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(totalSeconds)))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .vaultGlass(Capsule())
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var text: String {
        if totalSeconds > 0 { return "+\(totalSeconds)s" }
        if totalSeconds < 0 { return "−\(abs(totalSeconds))s" }
        return "0s"
    }
}
