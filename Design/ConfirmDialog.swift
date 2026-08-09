import SwiftUI

/// Themed stand-in for `.alert` used when the message needs styled text.
/// A system alert is rendered by `UIAlertController`, which takes only the plain
/// string and discards every `Text` attribute, so emphasis has to live in our own view.
struct ConfirmDialog<Message: View>: View {
    let title: String
    let confirmTitle: String
    var cancelTitle: String = "Cancel"
    var isDestructive: Bool = true
    @ViewBuilder var message: () -> Message
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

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
                    Button(cancelTitle, action: onCancel)
                        .buttonStyle(DialogButtonStyle(tint: CalcTheme.digitKey, foreground: .white))

                    Button(confirmTitle, action: onConfirm)
                        .buttonStyle(DialogButtonStyle(
                            tint: isDestructive ? Color.red.opacity(0.85) : CalcTheme.vaultAccent,
                            foreground: .white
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

private struct DialogButtonStyle: ButtonStyle {
    let tint: Color
    let foreground: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(foreground)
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
