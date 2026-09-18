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
    @FocusState private var focused: Field?
    @AccessibilityFocusState private var accessibilityFocus: AccessibilityElement?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                        .keyboardType(.numberPad)
                        .textContentType(.newPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding()
                        .background(RoundedRectangle(cornerRadius: 14).fill(theme.vaultCard))
                        .foregroundStyle(theme.primaryText)
                        .accessibilityLabel("Vault code")
                        .accessibilityHint("At least 8 characters.")
                        .accessibilityFocused($accessibilityFocus, equals: .password)

                    SecureField("Confirm code", text: $confirm)
                        .focused($focused, equals: .confirm)
                        .keyboardType(.numberPad)
                        .textContentType(.newPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding()
                        .background(RoundedRectangle(cornerRadius: 14).fill(theme.vaultCard))
                        .foregroundStyle(theme.primaryText)
                        .accessibilityLabel("Confirm vault code")

                    strengthMeter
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
            }
            .padding(24)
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

    private var strengthMeter: some View {
        let score = passwordStrength(password)
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.vaultCard)
                    Capsule()
                        .fill(score.color)
                        .frame(width: geo.size.width * score.fraction)
                        .animation(reduceMotion ? nil : CalcTheme.spring, value: score.fraction)
                }
            }
            .frame(height: 6)
            Text(score.label)
                .font(.callout)
                .foregroundStyle(theme.vaultSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Password strength")
        .accessibilityValue(score.label)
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

    private func passwordStrength(_ password: String) -> (fraction: CGFloat, label: String, color: Color) {
        var score = 0
        if password.count >= 8 { score += 1 }
        if password.count >= 12 { score += 1 }
        if password.rangeOfCharacter(from: .decimalDigits) != nil { score += 1 }
        if password.rangeOfCharacter(from: .letters) != nil { score += 1 }
        if password.rangeOfCharacter(from: CharacterSet.letters.inverted.intersection(CharacterSet.decimalDigits.inverted)) != nil {
            score += 1
        }
        switch score {
        case 0...1: return (0.25, "Weak", .red)
        case 2...3: return (0.55, "Okay", .orange)
        default: return (1.0, "Strong", .green)
        }
    }
}
