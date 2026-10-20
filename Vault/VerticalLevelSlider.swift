import SwiftUI

/// Vertical track that fills from the bottom, in the style of Netflix's brightness control.
/// Used for both volume and screen brightness during playback.
///
/// Built by hand rather than rotating a `Slider`: a rotated slider keeps its original hit area and
/// gesture axis, which makes dragging feel wrong.
struct VerticalLevelSlider: View {
    @Binding var value: Float
    let icon: String
    /// Shown at the bottom of the range, e.g. a crossed-out speaker at zero volume.
    var zeroIcon: String?
    var accessibilityTitle: String
    /// Called when a drag finishes, so the level is only written to disk once per adjustment.
    var onCommit: () -> Void = {}

    private let trackWidth: CGFloat = 44
    private let trackHeight: CGFloat = 190

    var body: some View {
        ZStack(alignment: .bottom) {
            Capsule()
                .fill(.white)
                .frame(width: trackWidth, height: fillHeight, alignment: .bottom)
                // Parent chrome animations would otherwise retarget the height from the center.
                .transaction { $0.animation = nil }

            Image(systemName: displayIcon)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 2)
                .padding(.bottom, 12)
                .transaction { $0.animation = nil }
        }
        .frame(width: trackWidth, height: trackHeight, alignment: .bottom)
        .vaultGlass(Capsule())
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
        .accessibilityLabel(accessibilityTitle)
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

    private var fillHeight: CGFloat {
        max(trackHeight * CGFloat(clamped), 0)
    }

    private var displayIcon: String {
        if let zeroIcon, clamped <= 0.001 { return zeroIcon }
        return icon
    }
}
