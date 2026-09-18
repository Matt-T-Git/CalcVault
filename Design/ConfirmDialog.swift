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
    @Environment(\.calcTheme) private var theme
    @AccessibilityFocusState private var focused: DialogElement?

    private enum DialogElement: Hashable {
        case title
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture { (onCancel ?? onConfirm)() }
                .accessibilityHidden(true)

            VStack(spacing: 12) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(theme.primaryText)
                    .accessibilityFocused($focused, equals: .title)

                message()
                    .font(.body)
                    .foregroundStyle(theme.vaultSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        dialogButtons
                    }
                    VStack(spacing: 10) {
                        dialogButtons
                    }
                }
                .padding(.top, 6)
            }
            .padding(22)
            .calcDialogWidth()
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(theme.vaultCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(theme.hairline, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 28, y: 14)
            .padding(.horizontal, 28)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("dialog.confirm")
        }
        .calcEscapeAction { (onCancel ?? onConfirm)() }
        .onAppear {
            CalcAccessibility.announce(title)
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                focused = .title
            }
        }
    }

    @ViewBuilder
    private var dialogButtons: some View {
        if let cancelTitle {
            Button(cancelTitle) { (onCancel ?? {})() }
                .buttonStyle(DialogButtonStyle(tint: theme.digitKey, label: theme.onDigitKey))
                .accessibilityHint("Closes this dialog without making changes.")
        }

        Button(confirmTitle, role: isDestructive ? .destructive : nil, action: onConfirm)
            .buttonStyle(DialogButtonStyle(
                tint: isDestructive ? Color(red: 0.85, green: 0.22, blue: 0.19) : theme.vaultAccent,
                label: isDestructive ? .white : theme.accentForeground
            ))
    }
}

extension AnyTransition {
    static var themedDialog: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.94))
    }
}

private struct DialogButtonStyle: ButtonStyle {
    let tint: Color
    var label: Color = .white
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(label)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.7 : 1))
            )
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.97 : 1))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
