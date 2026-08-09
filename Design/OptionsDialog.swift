import SwiftUI

/// Themed dialog offering several courses of action, for choices that a two-button
/// confirm cannot express — such as deciding what happens to files inside a deleted folder.
struct OptionsDialog<Message: View>: View {
    struct Option: Identifiable {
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

    let title: String
    @ViewBuilder var message: () -> Message
    let options: [Option]
    var cancelTitle: String = "Cancel"
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

            VStack(spacing: 14) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)

                message()
                    .font(.subheadline)
                    .foregroundStyle(CalcTheme.vaultSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 8) {
                    ForEach(options) { option in
                        Button(action: option.action) {
                            HStack(spacing: 12) {
                                Image(systemName: option.systemImage)
                                    .font(.system(size: 15, weight: .semibold))
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.title)
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    if let subtitle = option.subtitle {
                                        Text(subtitle)
                                            .font(.system(size: 12, design: .rounded))
                                            .opacity(0.75)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(OptionRowStyle(isDestructive: option.isDestructive))
                    }
                }
                .padding(.top, 2)

                Button(cancelTitle, action: onCancel)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(CalcTheme.vaultSecondary)
                    .padding(.top, 2)
            }
            .padding(22)
            .frame(maxWidth: 340)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(CalcTheme.vaultCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(.white.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 28, y: 14)
            .padding(.horizontal, 24)
        }
    }
}

private struct OptionRowStyle: ButtonStyle {
    let isDestructive: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isDestructive ? Color(red: 1, green: 0.45, blue: 0.4) : .white)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.white.opacity(configuration.isPressed ? 0.16 : 0.08))
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
