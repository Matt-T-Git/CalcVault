import SwiftUI

/// Rebuilds this iPhone's vault from an encrypted iCloud backup.
///
/// Offered during setup, because a restore replaces the vault wholesale and
/// only makes sense before one exists.
struct CloudRestoreView: View {
    let onFinished: () -> Void
    let onCancel: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme

    @State private var step: Step = .searching
    @State private var summary: CloudRestoreService.Summary?
    @State private var typedRecoveryKey = ""
    @State private var newCode = ""
    @State private var confirmCode = ""
    @State private var newDecoyCode = ""
    @State private var needsDecoyCode = false
    @State private var recoveryKey: RecoveryKey?
    @State private var errorText: String?
    @AccessibilityFocusState private var focusedElement: Element?

    private enum Step { case searching, notFound, enterKey, downloading, chooseCode }
    private enum Element: Hashable { case title }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.vaultBackground.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        switch step {
                        case .searching: searchingStep
                        case .notFound: notFoundStep
                        case .enterKey: enterKeyStep
                        case .downloading: downloadingStep
                        case .chooseCode: chooseCodeStep
                        }

                        if let errorText {
                            Text(errorText)
                                .font(.footnote)
                                .foregroundStyle(.red.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .navigationTitle("Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                        .disabled(step == .downloading)
                }
            }
        }
        // A half-restored vault is worse than none, so the sheet cannot be
        // swiped away mid-download.
        .interactiveDismissDisabled(step == .downloading)
        .task { await search() }
    }

    // MARK: - Steps

    private var searchingStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            ProgressView()
            Text("Looking for a backup in iCloud…")
                .foregroundStyle(theme.vaultSecondary)
        }
    }

    private var notFoundStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("No backup found", "There’s no Calc backup in this iCloud account.")
            Button("Go Back", action: onCancel)
                .buttonStyle(.borderedProminent)
                .tint(theme.vaultAccent)
        }
    }

    private var enterKeyStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Enter your recovery key", "This is the only way to open your backup.")

            if let summary {
                Text(backupDescription(summary))
                    .font(.footnote)
                    .foregroundStyle(theme.vaultSecondary)
            }

            TextField("Recovery key", text: $typedRecoveryKey, axis: .vertical)
                .font(.system(.body, design: .monospaced))
                .lineLimit(2...4)
                .vaultCodeField()
                .padding()
                .background(RoundedRectangle(cornerRadius: 14).fill(theme.vaultCard))
                .foregroundStyle(theme.primaryText)
                .accessibilityLabel("Recovery key")
                .accessibilityHint("Dashes and spacing do not matter.")

            primaryButton("Continue", isEnabled: !typedRecoveryKey.isEmpty) {
                Task { await validateKey() }
            }
        }
    }

    private var downloadingStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Restoring", "This \(CurrentDevice.name) stays awake until restore finishes. Switching away or locking it stops the download.")
            BackupProgressRow(status: session.backupStatus)
        }
    }

    private var chooseCodeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Choose a new code", "Your old code didn’t travel with the backup, so pick a new one.")

            SecureField("Code", text: $newCode)
                .vaultCodeField()
                .padding()
                .background(RoundedRectangle(cornerRadius: 14).fill(theme.vaultCard))
                .foregroundStyle(theme.primaryText)
                .accessibilityLabel("New vault code")

            SecureField("Confirm code", text: $confirmCode)
                .vaultCodeField()
                .padding()
                .background(RoundedRectangle(cornerRadius: 14).fill(theme.vaultCard))
                .foregroundStyle(theme.primaryText)
                .accessibilityLabel("Confirm new vault code")

            VaultCodeStrengthMeter(code: newCode)

            if needsDecoyCode {
                Text("This backup includes a decoy vault. Give it a different code.")
                    .font(.footnote)
                    .foregroundStyle(theme.vaultSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                SecureField("Decoy code", text: $newDecoyCode)
                    .vaultCodeField()
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 14).fill(theme.vaultCard))
                    .foregroundStyle(theme.primaryText)
                    .accessibilityLabel("New decoy code")
            }

            primaryButton("Finish", isEnabled: canFinish) {
                Task { await finish() }
            }
        }
    }

    // MARK: - Pieces

    private func heading(_ title: LocalizedStringKey, _ body: LocalizedStringKey) -> some View {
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

    private func primaryButton(
        _ title: LocalizedStringKey,
        isEnabled: Bool,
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
        .disabled(!isEnabled || session.isBusy)
        .padding(.top, 8)
    }

    private var canFinish: Bool {
        newCode.count >= 8
            && newCode == confirmCode
            && (!needsDecoyCode || (newDecoyCode.count >= 8 && newDecoyCode != newCode))
    }

    private func backupDescription(_ summary: CloudRestoreService.Summary) -> String {
        let size = ByteCountFormatStyle(style: .file).format(summary.totalBytes)
        guard let updated = summary.updatedAt else {
            return String(localized: "\(summary.itemCount) items · \(size)")
        }
        let when = updated.formatted(.relative(presentation: .named))
        return String(localized: "\(summary.itemCount) items · \(size) · backed up \(when)")
    }

    // MARK: - Actions

    private func search() async {
        do {
            summary = try await session.findCloudBackup()
            step = summary == nil ? .notFound : .enterKey
        } catch {
            errorText = (error as? SecurityError)?.errorDescription ?? error.localizedDescription
            step = .notFound
        }
        focusedElement = .title
    }

    private func validateKey() async {
        errorText = nil
        do {
            let key = try RecoveryKey(userInput: typedRecoveryKey)
            // Proves the key is right before the user waits on a download.
            needsDecoyCode = try await session.cloudBackupContainsDecoy(recoveryKey: key)
            recoveryKey = key
            typedRecoveryKey = ""
            step = .chooseCode
            focusedElement = .title
        } catch {
            Haptics.error()
            errorText = (error as? SecurityError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func finish() async {
        guard let recoveryKey else { return }
        errorText = nil
        step = .downloading
        do {
            try await session.restoreFromCloudBackup(
                recoveryKey: recoveryKey,
                newPassword: newCode,
                newDecoyPassword: needsDecoyCode ? newDecoyCode : nil
            )
            newCode = ""
            confirmCode = ""
            newDecoyCode = ""
            CalcAccessibility.announce("Restore complete")
            onFinished()
        } catch {
            Haptics.error()
            errorText = (error as? SecurityError)?.errorDescription ?? error.localizedDescription
            step = .chooseCode
        }
    }
}
