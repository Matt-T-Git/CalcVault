import SwiftUI

/// Elapsed time, the seek track, and the total on one glass capsule.
///
/// The track is drawn by hand: thin, no thumb, thicker while dragging. The accessibility
/// element is a real `Slider` through `accessibilityRepresentation`, so VoiceOver, Voice
/// Control, and Full Keyboard Access keep system slider behaviour. `MediaChrome` is the only
/// intended host.
struct TimelinePill: View {
    let transport: PlaybackTransport
    let onInteraction: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 2) {
                    HStack {
                        elapsedLabel
                        Spacer()
                        trailingLabel
                    }
                    track
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .vaultGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else {
                HStack(spacing: 12) {
                    elapsedLabel
                    track
                    trailingLabel
                }
                .padding(.horizontal, 18)
                .vaultGlass(Capsule())
            }
        }
        .font(.caption.weight(.semibold))
        .monospacedDigit()
        .accessibilityRepresentation {
            Slider(
                value: Binding(get: { transport.position }, set: { transport.scrub(to: $0) }),
                in: 0...max(transport.duration, 0.1),
                onEditingChanged: { editing in
                    if editing {
                        onInteraction()
                        transport.beginScrub()
                    } else {
                        transport.endScrub()
                    }
                }
            ) {
                Text("Playback position")
            }
            .accessibilityValue("\(Self.timeLabel(transport.position)) of \(Self.timeLabel(transport.duration))")
            .accessibilityHint("Adjusts the current playback position.")
            .accessibilityIdentifier(PlaybackControlID.playbackPosition.rawValue)
        }
    }

    private var elapsedLabel: some View {
        Text(Self.timeLabel(transport.position))
            .opacity(transport.isScrubbing ? 1 : 0.85)
    }

    private var trailingLabel: some View {
        Text("−" + Self.timeLabel(remaining))
            .opacity(transport.isScrubbing ? 1 : 0.85)
    }

    private var remaining: Double {
        guard transport.duration > 0 else { return 0 }
        return max(transport.duration - transport.position, 0)
    }

    private var fraction: Double {
        guard transport.duration > 0 else { return 0 }
        return min(max(transport.position / transport.duration, 0), 1)
    }

    private var track: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.3))
                Capsule()
                    .fill(.white)
                    .frame(width: proxy.size.width * fraction)
            }
            .frame(height: transport.isScrubbing ? 10 : 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { drag in
                        if !transport.isScrubbing {
                            onInteraction()
                            transport.beginScrub()
                        }
                        transport.scrub(to: seconds(atGlobalX: drag.location.x, in: frame))
                    }
                    .onEnded { _ in
                        transport.endScrub()
                    }
            )
        }
        .frame(height: 44)
        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: transport.isScrubbing)
    }

    /// Global coordinates are never mirrored, so right-to-left is handled here to match the
    /// fill, which grows from the leading edge.
    private func seconds(atGlobalX x: CGFloat, in frame: CGRect) -> Double {
        guard frame.width > 0 else { return 0 }
        let offset = layoutDirection == .rightToLeft ? frame.maxX - x : x - frame.minX
        return Double(min(max(offset / frame.width, 0), 1)) * transport.duration
    }

    static func timeLabel(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let minutes = total / 60
        let remainder = total % 60
        if minutes >= 60 {
            return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, remainder)
        }
        return String(format: "%d:%02d", minutes, remainder)
    }
}
