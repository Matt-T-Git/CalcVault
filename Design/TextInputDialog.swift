import SwiftUI

/// Themed prompt with a text field — system alerts can't host styled editable text.
struct TextInputDialog: View {
    let title: String
    let message: String?
    let confirmTitle: String
    var cancelTitle: String = "Cancel"
    var placeholder: String = ""
    @Binding var text: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    @Environment(\.calcTheme) private var theme
    @FocusState private var focused: Bool
    @AccessibilityFocusState private var accessibilityFocused: DialogElement?

    private enum DialogElement: Hashable {
        case input
    }

    private var canConfirm: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)
                .accessibilityHidden(true)

            VStack(spacing: 14) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(theme.primaryText)

                if let message {
                    Text(message)
                        .font(.body)
                        .foregroundStyle(theme.vaultSecondary)
                        .multilineTextAlignment(.center)
                }

                TextField(placeholder, text: $text)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.digitKey))
                    .foregroundStyle(theme.onDigitKey)
                    .focused($focused)
                    .accessibilityLabel(title)
                    .accessibilityFocused($accessibilityFocused, equals: .input)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        Button(cancelTitle, action: onCancel)
                            .buttonStyle(PromptButtonStyle(tint: theme.digitKey, label: theme.onDigitKey))

                        Button(confirmTitle, action: onConfirm)
                            .buttonStyle(PromptButtonStyle(tint: theme.vaultAccent, label: theme.accentForeground))
                            .disabled(!canConfirm)
                            .opacity(canConfirm ? 1 : 0.45)
                    }
                    VStack(spacing: 10) {
                        Button(cancelTitle, action: onCancel)
                            .buttonStyle(PromptButtonStyle(tint: theme.digitKey, label: theme.onDigitKey))

                        Button(confirmTitle, action: onConfirm)
                            .buttonStyle(PromptButtonStyle(tint: theme.vaultAccent, label: theme.accentForeground))
                            .disabled(!canConfirm)
                            .opacity(canConfirm ? 1 : 0.45)
                    }
                }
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
            .padding(.horizontal, 28)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("dialog.textInput")
        }
        .calcEscapeAction(onCancel)
        .onAppear {
            focused = true
            CalcAccessibility.announce(title)
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                accessibilityFocused = .input
            }
        }
    }
}

private struct PromptButtonStyle: ButtonStyle {
    let tint: Color
    var label: Color = .white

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
    }
}
