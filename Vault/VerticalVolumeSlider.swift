import SwiftUI

/// Vertical volume track that fills from the bottom, in the style of Netflix's brightness control.
///
/// Built by hand rather than rotating a `Slider`: a rotated slider keeps its original hit area and
/// gesture axis, which makes dragging feel wrong.
struct VerticalVolumeSlider: View {
    @Binding var value: Float
    /// Called when a drag finishes, so the level is only written to disk once per adjustment.
    var onCommit: () -> Void

    private let trackWidth: CGFloat = 44
    private let trackHeight: CGFloat = 190

    var body: some View {
        ZStack(alignment: .bottom) {
            Capsule()
                .fill(.ultraThinMaterial)

            Capsule()
                .fill(CalcTheme.vaultAccent)
                .frame(height: max(trackHeight * CGFloat(clamped), 0))

            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 2)
                .padding(.bottom, 12)
        }
        .frame(width: trackWidth, height: trackHeight)
        .clipShape(Capsule())
        .overlay(
            Capsule().stroke(.white.opacity(0.12), lineWidth: 1)
        )
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    let fraction = 1 - (gesture.location.y / trackHeight)
                    value = Float(min(max(fraction, 0), 1))
                }
                .onEnded { _ in onCommit() }
        )
        .accessibilityElement()
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int(clamped * 100)) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                value = min(clamped + 0.1, 1)
            case .decrement:
                value = max(clamped - 0.1, 0)
            @unknown default:
                break
            }
            onCommit()
        }
    }

    private var clamped: Float {
        min(max(value, 0), 1)
    }

    private var icon: String {
        clamped <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill"
    }
}
