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
    @State private var errorText: String?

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
                Text(
                    session.iCloudBackupEnabled
                        ? "Your files are uploaded already encrypted. Only your recovery key can open them."
                        : "Your files are encrypted on this iPhone before they are uploaded. Apple can’t read them, and neither can we."
                )
            }
            .listRowBackground(theme.vaultCard)

            if session.backupStatus.phase.isActive {
                Section {
                    BackupProgressRow(status: session.backupStatus)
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
                    Text("This deletes the backup from iCloud. The files on this iPhone are not touched.")
                }
                .listRowBackground(theme.vaultCard)
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.vaultBackground)
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showRecoveryKeySheet) {
            RecoveryKeySheet(
                onConfirmed: { key in
                    pendingRecoveryKey = key
                    showRecoveryKeySheet = false
                    // The decoy vault has its own code, and its master key
                    // cannot be re-sealed without it.
                    if session.decoyConfigured {
                        showDecoyPrompt = true
                    } else {
                        Task { await enable(decoyCode: nil) }
                    }
                },
                onCancel: {
                    pendingRecoveryKey = nil
                    showRecoveryKeySheet = false
                }
            )
        }
        .sheet(isPresented: $showDecoyPrompt) {
            decoyPromptSheet
        }
        .overlay {
            if showTurnOffConfirm {
                ConfirmDialog(
                    title: String(localized: "Turn off backup?"),
                    confirmTitle: String(localized: "Turn Off"),
                    message: {
                        Text("The encrypted copy in iCloud will be deleted. Your files stay on this iPhone.")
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
                } footer: {
                    Text("Enter your decoy code once so it can be backed up too. Skip this and only the real vault is backed up.")
                }
            }
            .navigationTitle("Decoy Vault")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip") {
                        showDecoyPrompt = false
                        Task { await enable(decoyCode: nil) }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue") {
                        let code = decoyCode
                        decoyCode = ""
                        showDecoyPrompt = false
                        Task { await enable(decoyCode: code) }
                    }
                    .disabled(decoyCode.count < 8)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Actions

    private func enable(decoyCode: String?) async {
        guard let key = pendingRecoveryKey else { return }
        errorText = nil
        do {
            try await session.enableCloudBackup(recoveryKey: key, decoyCode: decoyCode)
            pendingRecoveryKey = nil
            CalcAccessibility.announce("Backup turned on")
        } catch {
            Haptics.error()
            errorText = (error as? SecurityError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func backUpNow() async {
        errorText = nil
        do {
            try await session.backUpNow()
        } catch {
            errorText = (error as? SecurityError)?.errorDescription ?? error.localizedDescription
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
