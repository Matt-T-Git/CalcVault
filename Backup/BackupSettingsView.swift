import SwiftUI

/// Controls for encrypted iCloud backup, reached from Settings.
struct BackupSettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme

    @State private var showRecoveryKeySheet = false
    @State private var showDecoyPrompt = false
    @State private var showTurnOffConfirm = false
    @State private var pendingRecoveryKey: RecoveryKey?
    @State private var decoyCode = ""
    @State private var pendingDecoyBackup: PendingDecoyBackup?
    @State private var errorText: String?
    @FocusState private var decoyFieldFocused: Bool

    private enum PendingDecoyBackup {
        case skip
        case include(String)
    }

    var body: some View {
        List {
            Section {
                if session.iCloudBackupEnabled {
                    LabeledContent("Backup") { Text("On") }
                        .accessibilityElement(children: .combine)

                    if let last = session.backupStatus.lastCompletedAt {
                        LabeledContent("Last backed up") {
                            Text(last, format: .relative(presentation: .named))
                        }
                        .accessibilityElement(children: .combine)
                    }

                    Button("Back Up Now") {
                        Task { await backUpNow() }
                    }
                    .disabled(session.backupStatus.phase.isActive || session.isBusy)
                } else {
                    Button("Turn On Backup") {
                        showRecoveryKeySheet = true
                    }
                    .disabled(session.isBusy)
                }
            } header: {
                Text("iCloud Backup")
            } footer: {
                backupExplanation
            }
            .listRowBackground(theme.vaultCard)

            if isBackupRunning {
                Section {
                    BackupProgressRow(status: session.backupStatus)
                } footer: {
                    Text(keepOpenExplanation)
                }
                .listRowBackground(theme.vaultCard)
            }

            if case .failed(let message) = session.backupStatus.phase {
                Section {
                    Text(message)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .listRowBackground(theme.vaultCard)
            }

            if let errorText {
                Section {
                    Text(errorText)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .listRowBackground(theme.vaultCard)
            }

            if session.iCloudBackupEnabled {
                Section {
                    Button("Turn Off Backup", role: .destructive) {
                        showTurnOffConfirm = true
                    }
                    .disabled(session.isBusy)
                } footer: {
                    Text("This deletes the backup from iCloud. The files on this \(CurrentDevice.name) are not touched.")
                }
                .listRowBackground(theme.vaultCard)
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.vaultBackground)
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showRecoveryKeySheet, onDismiss: handleRecoveryKeyDismissed) {
            RecoveryKeySheet(
                onConfirmed: confirmRecoveryKey,
                onCancel: cancelRecoveryKey
            )
        }
        .sheet(isPresented: $showDecoyPrompt, onDismiss: handleDecoyPromptDismissed) {
            decoyPromptSheet
        }
        .overlay {
            if showTurnOffConfirm {
                ConfirmDialog(
                    title: String(localized: "Turn off backup?"),
                    confirmTitle: String(localized: "Turn Off"),
                    message: {
                        Text("The encrypted copy in iCloud will be deleted. Your files stay on this \(CurrentDevice.name).")
                    },
                    onCancel: { showTurnOffConfirm = false },
                    onConfirm: {
                        showTurnOffConfirm = false
                        Task { await disable() }
                    }
                )
            }
        }
    }

    private var decoyPromptSheet: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Decoy code", text: $decoyCode)
                        .vaultCodeField()
                        .focused($decoyFieldFocused)
                        .accessibilityHint("Used once to include the decoy vault in this backup.")
                } footer: {
                    Text("Enter your decoy code once so it can be backed up too. Skip this and only the real vault is backed up.")
                }
            }
            .navigationTitle("Decoy Vault")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip", action: skipDecoyBackup)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue", action: confirmDecoyCode)
                        .disabled(decoyCode.count < 8)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Copy

    private var isBackupRunning: Bool {
        session.isBusy || session.backupStatus.phase.isActive
    }

    private var keepOpenExplanation: String {
        String(localized: "You can leave this screen. This device stays awake until backup finishes. Switching away or locking it stops the upload, and you will need to start again from the beginning.")
    }

    private var encryptionExplanation: String.LocalizationValue {
        if session.iCloudBackupEnabled {
            "Your files are already backed up and fully encrypted. Apple can’t read them, and neither can we. **Only your recovery key can open them.**"
        } else {
            "Your files are fully encrypted on this device before they are uploaded. Apple can’t read them, and neither can we."
        }
    }

    private var backupExplanation: Text {
        var text = AttributedString(localized: encryptionExplanation)
        if !isBackupRunning {
            text.append(AttributedString("\n\n"))
            text.append(AttributedString(keepOpenExplanation))
        }
        return Text(text)
    }

    // MARK: - Actions

    private func confirmRecoveryKey(_ key: RecoveryKey) {
        pendingRecoveryKey = key
        showRecoveryKeySheet = false
    }

    private func cancelRecoveryKey() {
        pendingRecoveryKey = nil
        showRecoveryKeySheet = false
    }

    /// Presenting the decoy sheet (or starting backup) while the recovery-key
    /// sheet is still tearing down is what used to race SwiftUI.
    private func handleRecoveryKeyDismissed() {
        guard pendingRecoveryKey != nil else { return }
        if session.decoyConfigured {
            showDecoyPrompt = true
        } else {
            Task { await enable(decoyCode: nil) }
        }
    }

    private func skipDecoyBackup() {
        pendingDecoyBackup = .skip
        dismissDecoyPrompt()
    }

    private func confirmDecoyCode() {
        pendingDecoyBackup = .include(decoyCode)
        decoyCode = ""
        dismissDecoyPrompt()
    }

    private func dismissDecoyPrompt() {
        decoyFieldFocused = false
        showDecoyPrompt = false
    }

    /// Work starts only after the keyboard and sheet are gone. Starting it
    /// from the Continue button crashed: the field was still first responder
    /// on a dismissing medium sheet.
    private func handleDecoyPromptDismissed() {
        guard let pendingDecoyBackup else { return }
        self.pendingDecoyBackup = nil
        switch pendingDecoyBackup {
        case .skip:
            Task { await enable(decoyCode: nil) }
        case .include(let code):
            Task { await enable(decoyCode: code) }
        }
    }

    private func enable(decoyCode: String?) async {
        guard let key = pendingRecoveryKey else { return }
        errorText = nil
        CalcAccessibility.announce("Preparing backup")
        do {
            try await session.enableCloudBackup(recoveryKey: key, decoyCode: decoyCode)
            pendingRecoveryKey = nil
            CalcAccessibility.announce("Backup turned on")
        } catch {
            Haptics.error()
            if case .failed = session.backupStatus.phase {
                errorText = nil
            } else {
                errorText = (error as? SecurityError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func backUpNow() async {
        errorText = nil
        CalcAccessibility.announce("Preparing backup")
        do {
            try await session.backUpNow()
        } catch {
            if case .failed = session.backupStatus.phase {
                errorText = nil
            } else {
                errorText = (error as? SecurityError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func disable() async {
        errorText = nil
        do {
            try await session.disableCloudBackup()
            CalcAccessibility.announce("Backup turned off")
        } catch {
            errorText = (error as? SecurityError)?.errorDescription ?? error.localizedDescription
        }
    }
}
