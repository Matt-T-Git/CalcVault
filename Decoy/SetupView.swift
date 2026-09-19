import SwiftUI
import LocalAuthentication

struct SetupView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @State private var password: String = ""
    @State private var confirm: String = ""
    @State private var enableBiometrics = true
    @State private var biometricAvailable = false
    @State private var biometricType: LABiometryType = .none
    @State private var errorText: String?
    @State private var showRestore = false
    @State private var showTransfer = false
    @FocusState private var focused: Field?
    @AccessibilityFocusState private var accessibilityFocus: AccessibilityElement?

    private enum Field { case password, confirm }
    private enum AccessibilityElement: Hashable {
        case title
        case password
    }

    private var biometricLabel: String {
        switch biometricType {
        case .touchID: "Touch ID"
        case .faceID: "Face ID"
        case .opticID: "Optic ID"
        default: "Biometrics"
        }
    }

    private var biometricSymbol: String {
        switch biometricType {
        case .touchID: "touchid"
        case .opticID: "opticid"
        default: "faceid"
        }
    }

    var body: some View {
        ZStack {
            theme.vaultBackground.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 24) {
                Button {
                    session.dismissSetupToCalculator()
                    password = ""
                    confirm = ""
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .foregroundStyle(theme.vaultSecondary)
                }
                .padding(.top, 8)
                .accessibilityLabel("Back to calculator")
                .accessibilityHint("Cancels vault setup.")

                VStack(alignment: .leading, spacing: 8) {
                    Text("Store Memory")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(theme.primaryText)
                        .accessibilityFocused($accessibilityFocus, equals: .title)
                    Text("Choose a code to protect calculator memory. At least 8 characters.")
                        .font(.body)
                        .foregroundStyle(theme.vaultSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(spacing: 14) {
                    SecureField("Code", text: $password)
                        .focused($focused, equals: .password)
                        .vaultCodeField()
                        .padding()
                        .background(RoundedRectangle(cornerRadius: 14).fill(theme.vaultCard))
                        .foregroundStyle(theme.primaryText)
                        .accessibilityLabel("Vault code")
                        .accessibilityHint("At least 8 characters.")
                        .accessibilityFocused($accessibilityFocus, equals: .password)

                    SecureField("Confirm code", text: $confirm)
                        .focused($focused, equals: .confirm)
                        .vaultCodeField()
                        .padding()
                        .background(RoundedRectangle(cornerRadius: 14).fill(theme.vaultCard))
                        .foregroundStyle(theme.primaryText)
                        .accessibilityLabel("Confirm vault code")

                    VaultCodeStrengthMeter(code: password)
                }

                if biometricAvailable {
                    Toggle(isOn: $enableBiometrics) {
                        Label("Use \(biometricLabel)", systemImage: biometricSymbol)
                            .foregroundStyle(theme.primaryText)
                    }
                    .tint(theme.vaultAccent)
                }

                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.red.opacity(0.9))
                        .accessibilityAddTraits(.isStaticText)
                }

                Spacer()

                Button {
                    Task { await create() }
                } label: {
                    Group {
                        if session.isBusy {
                            ProgressView().tint(theme.accentForeground)
                        } else {
                            Text("Continue")
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Capsule().fill(canSubmit ? theme.vaultAccent : theme.vaultCard))
                    .foregroundStyle(canSubmit ? theme.accentForeground : theme.primaryText)
                }
                .disabled(!canSubmit || session.isBusy)
                .accessibilityIdentifier("setup.continue")
                .accessibilityHint(canSubmit ? "Creates the encrypted vault." : "Enter matching codes of at least 8 characters.")

                VStack(spacing: 4) {
                    Button("Restore from iCloud backup") {
                        showRestore = true
                    }
                    .accessibilityIdentifier("setup.restore")
                    .accessibilityHint("Rebuilds Memory from an encrypted backup using your recovery key.")

                    Button("Transfer from your old device") {
                        showTransfer = true
                    }
                    .accessibilityIdentifier("setup.transfer")
                    .accessibilityHint("Copies Memory directly from another device nearby.")
                }
                .font(.callout)
                .foregroundStyle(theme.vaultSecondary)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(24)
        }
        .fullScreenCover(isPresented: $showRestore) {
            CloudRestoreView(
                onFinished: { showRestore = false },
                onCancel: { showRestore = false }
            )
        }
        .fullScreenCover(isPresented: $showTransfer) {
            VaultTransferView(role: .receiver) {
                showTransfer = false
                session.refreshConfig()
            }
        }
        .onAppear {
            if password.isEmpty {
                password = session.consumePendingSetupPassword() ?? ""
            }
            if password.isEmpty == false { focused = .confirm }
            else { focused = .password }
            checkBiometrics()
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                accessibilityFocus = password.isEmpty ? .password : .title
            }
        }
        .onDisappear {
            session.clearPendingSetupPassword()
        }
    }

    private var canSubmit: Bool {
        password.count >= 8 && password == confirm
    }

    private func create() async {
        errorText = nil
        guard canSubmit else { return }
        do {
            try await session.completeSetup(password: password, enableBiometrics: enableBiometrics && biometricAvailable)
            session.clearPendingSetupPassword()
            password = ""
            confirm = ""
            CalcAccessibility.announce("Vault setup complete")
        } catch {
            Haptics.error()
            errorText = error.localizedDescription
            CalcAccessibility.announce(error.localizedDescription)
        }
    }

    private func checkBiometrics() {
        let context = LAContext()
        var error: NSError?
        biometricAvailable = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        biometricType = context.biometryType
    }
}
