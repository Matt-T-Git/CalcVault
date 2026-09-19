import SwiftUI

/// Generates a recovery key, shows it exactly once, and makes the user prove
/// they wrote it down before backup can be switched on.
///
/// The confirmation step is not ceremony. The key is the only way back into a
/// cloud backup, it is never stored on the device, and Apple cannot recover
/// it, so a user who skips past this screen has an unusable backup and no way
/// to find out until they need it.
struct RecoveryKeySheet: View {
    /// Called once the user has seen and re-entered the key correctly.
    let onConfirmed: (RecoveryKey) -> Void
    let onCancel: () -> Void

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var step: Step = .intro
    @State private var recoveryKey: RecoveryKey?
    @State private var typedKey = ""
    @State private var errorText: String?
    @State private var didCopy = false
    @FocusState private var confirmFieldFocused: Bool
    @AccessibilityFocusState private var focusedElement: Element?

    private enum Step { case intro, reveal, confirm }
    private enum Element: Hashable { case title }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.vaultBackground.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        switch step {
                        case .intro: introStep
                        case .reveal: revealStep
                        case .confirm: confirmStep
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .navigationTitle("Recovery Key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
            }
        }
        // The key is on screen in plain text. Blank it for screenshots,
        // recordings and AirPlay the same way decrypted media is handled.
        .protectFromScreenCapture(enabled: step == .reveal)
        .interactiveDismissDisabled()
    }

    // MARK: - Steps

    private var introStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(
                title: "Save a recovery key",
                body: """
                iCloud backup stores your files already encrypted. The key that \
                opens them is protected by a recovery key instead of your code, \
                because a short code could be guessed by someone who copied the \
                backup.
                """
            )

            bulletPoint(
                "lock.icloud",
                "Your recovery key never leaves this \(CurrentDevice.name) and is never sent to iCloud."
            )
            bulletPoint(
                "eye",
                "You will see it once. **Write it down** and **keep it in a safe place.**"
            )
            bulletPoint(
                "exclamationmark.triangle",
                "It is the only way to restore a backup. If you lose it, no one can open the backup."
            )

            primaryButton("Continue") {
                generateKey()
            }
        }
    }

    private var revealStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(
                title: "Write this down",
                body: "This is the only time your recovery key is shown. **Keep it in a safe place.** It is the only way to restore a backup."
            )

            Text(recoveryKey?.formatted ?? "")
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .foregroundStyle(theme.primaryText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(theme.vaultCard)
                )
                .accessibilityLabel("Recovery key")
                // Read out character by character so it can be transcribed.
                .accessibilityValue(spellOut(recoveryKey?.formatted ?? ""))

            HStack(spacing: 12) {
                Button {
                    copyKey()
                } label: {
                    Label(
                        didCopy ? "Copied" : "Copy",
                        systemImage: didCopy ? "checkmark" : "doc.on.doc"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Capsule().fill(theme.vaultCard))
                    .foregroundStyle(theme.primaryText)
                }
                .accessibilityHint("Copies the recovery key. It is removed from the clipboard after one minute.")

                if let key = recoveryKey {
                    ShareLink(item: key.formatted) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(theme.vaultCard))
                            .foregroundStyle(theme.primaryText)
                    }
                }
            }
            .labelStyle(.titleAndIcon)

            primaryButton("I’ve saved it") {
                advance(to: .confirm)
                confirmFieldFocused = true
            }
        }
    }

    private var confirmStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeading(
                title: "Enter it back",
                body: "Type or paste your recovery key to confirm you have a copy."
            )

            TextField("Recovery key", text: $typedKey, axis: .vertical)
                .font(.system(.body, design: .monospaced))
                .lineLimit(2...4)
                .focused($confirmFieldFocused)
                .vaultCodeField()
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.vaultCard)
                )
                .foregroundStyle(theme.primaryText)
                .accessibilityLabel("Recovery key")
                .accessibilityHint("Dashes and spacing do not matter.")

            if let errorText {
                Text(errorText)
                    .font(.footnote)
                    .foregroundStyle(.red.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }

            primaryButton("Confirm", isEnabled: !typedKey.isEmpty) {
                confirm()
            }

            Button("Show the key again") {
                typedKey = ""
                errorText = nil
                advance(to: .reveal)
            }
            .font(.footnote)
            .foregroundStyle(theme.vaultSecondary)
        }
    }

    // MARK: - Pieces

    private func stepHeading(title: LocalizedStringKey, body: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundStyle(theme.primaryText)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focusedElement, equals: .title)
            Text(body)
                .font(.body)
                .foregroundStyle(theme.vaultSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func bulletPoint(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label {
            Text(text)
                .font(.callout)
                .foregroundStyle(theme.vaultSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(theme.vaultAccent)
        }
        .labelStyle(.titleAndIcon)
    }

    private func primaryButton(
        _ title: LocalizedStringKey,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Capsule().fill(isEnabled ? theme.vaultAccent : theme.vaultCard))
                .foregroundStyle(isEnabled ? theme.accentForeground : theme.vaultSecondary)
        }
        .disabled(!isEnabled)
        .padding(.top, 8)
    }

    // MARK: - Actions

    private func advance(to next: Step) {
        withAnimation(reduceMotion ? nil : CalcTheme.softSpring) {
            step = next
        }
        focusedElement = .title
    }

    private func generateKey() {
        do {
            recoveryKey = try RecoveryKey.generate()
            didCopy = false
            advance(to: .reveal)
        } catch {
            errorText = (error as? SecurityError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    private func copyKey() {
        guard let recoveryKey else { return }
        SecurePasteboard.copySecret(recoveryKey.formatted, clearAfter: 60)
        didCopy = true
        Haptics.success()
        CalcAccessibility.announce("Recovery key copied")
    }

    private func confirm() {
        guard let recoveryKey else { return }
        do {
            let typed = try RecoveryKey(userInput: typedKey)
            guard typed == recoveryKey else {
                throw SecurityError.recoveryKeyMismatch
            }
            typedKey = ""
            errorText = nil
            Haptics.success()
            onConfirmed(recoveryKey)
        } catch {
            Haptics.error()
            let message = (error as? SecurityError)?.errorDescription
                ?? error.localizedDescription
            errorText = message
            CalcAccessibility.announce(message)
        }
    }

    /// VoiceOver reads a run of letters and digits as a word. Spacing the
    /// characters makes the key transcribable by ear.
    private func spellOut(_ value: String) -> String {
        value.map(String.init).joined(separator: " ")
    }
}
