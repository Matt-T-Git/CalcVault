import SwiftUI

/// Themed stand-in for `.alert`, used for every popup in the app.
/// A system alert is rendered by `UIAlertController`, which takes only the plain
/// string and discards every `Text` attribute, so styled emphasis has to live in our own view.
///
/// Pass `cancelTitle: nil` for a single-button informational dialog.
struct ConfirmDialog<Message: View>: View {
    let title: String
    let confirmTitle: String
    var cancelTitle: String? = "Cancel"
    var isDestructive: Bool = true
    @ViewBuilder var message: () -> Message
    var onCancel: (() -> Void)?
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture { (onCancel ?? onConfirm)() }

            VStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)

                message()
                    .font(.subheadline)
                    .foregroundStyle(CalcTheme.vaultSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    if let cancelTitle {
                        Button(cancelTitle) { (onCancel ?? {})() }
                            .buttonStyle(DialogButtonStyle(tint: CalcTheme.digitKey))
                    }

                    Button(confirmTitle, action: onConfirm)
                        .buttonStyle(DialogButtonStyle(
                            tint: isDestructive ? Color(red: 0.85, green: 0.22, blue: 0.19) : CalcTheme.vaultAccent
                        ))
                }
                .padding(.top, 6)
            }
            .padding(22)
            .frame(maxWidth: 330)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(CalcTheme.vaultCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(.white.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 28, y: 14)
            .padding(.horizontal, 28)
        }
    }
}

extension AnyTransition {
    static var themedDialog: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.94))
    }
}

private struct DialogButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.7 : 1))
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
