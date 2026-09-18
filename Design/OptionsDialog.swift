import SwiftUI

struct OptionsDialogOption: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String?
    let systemImage: String
    var isDestructive: Bool = false
    let action: () -> Void

    init(
        title: String,
        subtitle: String? = nil,
        systemImage: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.isDestructive = isDestructive
        self.action = action
    }
}

/// Themed dialog offering several courses of action, for choices that a two-button
/// confirm cannot express — such as deciding what happens to files inside a deleted folder.
struct OptionsDialog<Message: View>: View {
    let title: String
    @ViewBuilder var message: () -> Message
    let options: [OptionsDialogOption]
    var cancelTitle: String = "Cancel"
    let onCancel: () -> Void
    @Environment(\.calcTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var focused: DialogElement?

    private enum DialogElement: Hashable {
        case title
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
                    .accessibilityFocused($focused, equals: .title)

                message()
                    .font(.body)
                    .foregroundStyle(theme.vaultSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 8) {
                    ForEach(options) { option in
                        Button(role: option.isDestructive ? .destructive : nil, action: option.action) {
                            Group {
                                if dynamicTypeSize.isAccessibilitySize {
                                    VStack(alignment: .leading, spacing: 8) {
                                        optionRowContent(option)
                                    }
                                } else {
                                    HStack(spacing: 12) {
                                        optionRowContent(option)
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                        }
                        .buttonStyle(OptionRowStyle(isDestructive: option.isDestructive))
                    }
                }
                .padding(.top, 2)

                Button(cancelTitle, action: onCancel)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.vaultSecondary)
                    .padding(.top, 2)
            }
            .padding(22)
            .calcDialogWidth(340)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(theme.vaultCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(theme.hairline, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 28, y: 14)
            .padding(.horizontal, 24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("dialog.options")
        }
        .calcEscapeAction(onCancel)
        .onAppear {
            CalcAccessibility.announce(title)
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                focused = .title
            }
        }
    }

    @ViewBuilder
    private func optionRowContent(_ option: OptionsDialogOption) -> some View {
        Image(systemName: option.systemImage)
            .font(.body.weight(.semibold))
            .frame(width: 24, alignment: .center)
        VStack(alignment: .leading, spacing: 2) {
            Text(option.title)
                .font(.body.weight(.semibold))
            if let subtitle = option.subtitle {
                Text(subtitle)
                    .font(.callout)
                    .opacity(0.75)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct OptionRowStyle: ButtonStyle {
    let isDestructive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.calcTheme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isDestructive ? Color(red: 1, green: 0.45, blue: 0.4) : theme.primaryText)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(configuration.isPressed ? theme.optionRowPressedFill : theme.optionRowFill)
            )
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.98 : 1))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
