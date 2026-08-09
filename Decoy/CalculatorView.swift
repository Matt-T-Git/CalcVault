import SwiftUI
import LocalAuthentication

struct CalculatorView: View {
    @Environment(AppSession.self) private var session
    @State private var engine = CalculatorEngine()
    @State private var showMemoryEntry = false
    @State private var memoryPassword = ""
    @State private var errorText: String?
    @State private var biometricAvailable = false

    var body: some View {
        ZStack {
            CalcTheme.keypadBackground.ignoresSafeArea()

            VStack(spacing: 12) {
                Spacer(minLength: 20)

                VStack(alignment: .trailing, spacing: 6) {
                    Text(engine.expressionHint)
                        .font(.system(size: 20, weight: .regular, design: .rounded))
                        .foregroundStyle(CalcTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .opacity(engine.expressionHint.isEmpty ? 0 : 1)

                    Text(engine.display)
                        .font(.system(size: displayFontSize, weight: .light, design: .rounded))
                        .foregroundStyle(CalcTheme.displayText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 8)

                keypad

                if session.isSetup && biometricAvailable && session.biometricsEnabled {
                    Button {
                        Task { await unlockBiometric() }
                    } label: {
                        Image(systemName: "faceid")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(CalcTheme.secondaryText)
                            .padding(.top, 4)
                            .padding(.bottom, 8)
                    }
                    .accessibilityLabel("Unlock memory")
                }
            }
            .padding(.bottom, 12)

            if showMemoryEntry {
                memorySheet
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(CalcTheme.softSpring, value: showMemoryEntry)
        .onAppear { checkBiometrics() }
    }

    private var displayFontSize: CGFloat {
        engine.display.count > 9 ? 56 : 72
    }

    private var keypad: some View {
        Grid(horizontalSpacing: 14, verticalSpacing: 14) {
            GridRow {
                clearOrMemoryKey
                functionKey("±") { engine.toggleSign() }
                functionKey("%") { engine.percent() }
                operatorKey("÷") { engine.setOperation(.divide) }
            }
            GridRow {
                digitKey("7")
                digitKey("8")
                digitKey("9")
                operatorKey("×") { engine.setOperation(.multiply) }
            }
            GridRow {
                digitKey("4")
                digitKey("5")
                digitKey("6")
                operatorKey("−") { engine.setOperation(.subtract) }
            }
            GridRow {
                digitKey("1")
                digitKey("2")
                digitKey("3")
                operatorKey("+") { engine.setOperation(.add) }
            }
            GridRow {
                Button {
                    engine.inputDigit("0")
                } label: {
                    Text("0")
                        .font(.system(size: 32, weight: .medium, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Capsule().fill(CalcTheme.digitKey))
                }
                .gridCellColumns(2)
                .frame(height: 76)

                Button {
                    engine.inputDecimal()
                } label: {
                    Text(".")
                }
                .buttonStyle(CalcKeyStyle(fill: CalcTheme.digitKey, pressedFill: CalcTheme.digitKeyPressed, foreground: .white))
                .frame(height: 76)

                operatorKey("=") { engine.equals() }
            }
        }
        .padding(.horizontal, 20)
    }

    private var clearOrMemoryKey: some View {
        Text("C")
            .font(.system(size: 32, weight: .medium, design: .rounded))
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Circle().fill(CalcTheme.functionKey))
            .frame(height: 76)
            .contentShape(Circle())
            .gesture(
                LongPressGesture(minimumDuration: 0.55)
                    .onEnded { _ in
                        Haptics.warning()
                        withAnimation(CalcTheme.spring) {
                            showMemoryEntry = true
                            errorText = nil
                            memoryPassword = ""
                        }
                    }
                    .exclusively(before: TapGesture().onEnded {
                        engine.clear()
                    })
            )
    }

    private func digitKey(_ d: String) -> some View {
        Button { engine.inputDigit(d) } label: { Text(d) }
            .buttonStyle(CalcKeyStyle(fill: CalcTheme.digitKey, pressedFill: CalcTheme.digitKeyPressed, foreground: .white))
            .frame(height: 76)
    }

    private func functionKey(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }
            .buttonStyle(CalcKeyStyle(fill: CalcTheme.functionKey, pressedFill: CalcTheme.digitKeyPressed, foreground: .black))
            .frame(height: 76)
    }

    private func operatorKey(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }
            .buttonStyle(CalcKeyStyle(fill: CalcTheme.operatorKey, pressedFill: CalcTheme.operatorKeyPressed, foreground: .white))
            .frame(height: 76)
    }

    private var memorySheet: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation { showMemoryEntry = false }
                }

            VStack(spacing: 16) {
                Capsule()
                    .fill(Color.white.opacity(0.25))
                    .frame(width: 40, height: 4)
                    .padding(.top, 10)

                Text("Memory")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)

                SecureField("Enter code", text: $memoryPassword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 18, design: .rounded))
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 14).fill(CalcTheme.digitKey))
                    .foregroundStyle(.white)
                    .padding(.horizontal)

                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.red.opacity(0.9))
                }

                HStack(spacing: 12) {
                    Button("Cancel") {
                        withAnimation { showMemoryEntry = false }
                    }
                    .foregroundStyle(CalcTheme.secondaryText)

                    Button {
                        Task { await submitMemory() }
                    } label: {
                        Text(session.isSetup ? "Recall" : "Store")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(CalcTheme.operatorKey))
                            .foregroundStyle(.white)
                    }
                    .disabled(memoryPassword.count < 8 || session.isBusy)
                    .opacity(memoryPassword.count < 8 ? 0.5 : 1)
                }
                .padding(.horizontal)
                .padding(.bottom, 20)
            }
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(CalcTheme.displayBackground)
            )
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func submitMemory() async {
        errorText = nil
        do {
            if session.isSetup {
                try await session.unlock(password: memoryPassword)
            } else {
                session.showSetup()
                // Pass password into setup via temporary handoff
                SetupPasswordHandoff.password = memoryPassword
                withAnimation { showMemoryEntry = false }
                return
            }
            withAnimation { showMemoryEntry = false }
            memoryPassword = ""
        } catch let error as SecurityError {
            Haptics.error()
            errorText = error.errorDescription
        } catch {
            Haptics.error()
            errorText = error.localizedDescription
        }
    }

    private func unlockBiometric() async {
        do {
            try await session.unlockWithBiometrics()
        } catch {
            Haptics.error()
        }
    }

    private func checkBiometrics() {
        let context = LAContext()
        var error: NSError?
        biometricAvailable = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }
}

enum SetupPasswordHandoff {
    @MainActor static var password: String = ""
}
