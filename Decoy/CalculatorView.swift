import SwiftUI
import LocalAuthentication

struct CalculatorView: View {
    @Environment(AppSession.self) private var session
    @State private var engine = CalculatorEngine()
    @State private var showMemoryEntry = false
    @State private var memoryPassword = ""
    @State private var errorText: String?
    @State private var biometricAvailable = false
    @State private var sheetDragOffset: CGFloat = 0
    @State private var scientificInverse = false
    @State private var angleUnit: CalculatorEngine.AngleUnit = .radians

    var body: some View {
        ZStack {
            CalcTheme.keypadBackground.ignoresSafeArea()

            GeometryReader { geo in
                let keySize = keySize(forWidth: geo.size.width)
                VStack(spacing: 10) {
                    // Leftover height goes to the readout, which hangs at its bottom edge so
                    // the number sits directly above the keys and no void opens up mid-screen.
                    display
                        .frame(maxHeight: .infinity, alignment: .bottom)

                    if session.scientificModeEnabled {
                        scientificKeypad(keySize: max(42, keySize * 0.58))
                    }
                    keypad(keySize: keySize)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.bottom, 10)

            if showMemoryEntry {
                memorySheet
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(CalcTheme.softSpring, value: showMemoryEntry)
        .onAppear { checkBiometrics() }
    }

    private var displayFontSize: CGFloat {
        engine.display.count > 9 ? 72 : 96
    }

    private static let keypadPadding: CGFloat = 12
    private static let keySpacing: CGFloat = 12
    /// Stops keys becoming absurd on iPad, where the keypad is centred instead.
    private static let keypadMaxWidth: CGFloat = 460

    /// Keys are sized from the available width so they stay perfectly circular.
    private func keySize(forWidth width: CGFloat) -> CGFloat {
        let usable = min(width, Self.keypadMaxWidth) - (Self.keypadPadding * 2) - (Self.keySpacing * 3)
        return max(56, usable / 4)
    }

    /// Rows breathe more than columns so the keypad covers the lower screen without
    /// stretching the keys into ovals.
    private func rowSpacing(keySize: CGFloat) -> CGFloat {
        min(max(keySize * 0.30, 12), 30)
    }

    private var display: some View {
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
        .padding(.horizontal, 24)
        .frame(maxWidth: Self.keypadMaxWidth)
        .contentShape(Rectangle())
        // Hidden biometric trigger. Mirrors "hold C to type your code", with nothing on
        // screen to hint that the readout is interactive.
        .gesture(
            LongPressGesture(minimumDuration: 0.9)
                .onEnded { _ in
                    guard session.isSetup, session.biometricsEnabled, biometricAvailable else { return }
                    Task { await unlockBiometric() }
                }
        )
    }

    private func keypad(keySize: CGFloat) -> some View {
        Grid(horizontalSpacing: Self.keySpacing, verticalSpacing: rowSpacing(keySize: keySize)) {
            GridRow {
                clearOrMemoryKey(keySize: keySize)
                functionKey("±", keySize: keySize) { engine.toggleSign() }
                functionKey("%", keySize: keySize) { engine.percent() }
                operatorKey("÷", keySize: keySize) { engine.setOperation(.divide) }
            }
            GridRow {
                digitKey("7", keySize: keySize)
                digitKey("8", keySize: keySize)
                digitKey("9", keySize: keySize)
                operatorKey("×", keySize: keySize) { engine.setOperation(.multiply) }
            }
            GridRow {
                digitKey("4", keySize: keySize)
                digitKey("5", keySize: keySize)
                digitKey("6", keySize: keySize)
                operatorKey("−", keySize: keySize) { engine.setOperation(.subtract) }
            }
            GridRow {
                digitKey("1", keySize: keySize)
                digitKey("2", keySize: keySize)
                digitKey("3", keySize: keySize)
                operatorKey("+", keySize: keySize) { engine.setOperation(.add) }
            }
            GridRow {
                Button {
                    engine.inputDigit("0")
                } label: {
                    Text("0")
                        .font(.system(size: keyFontSize(keySize), weight: .medium, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Capsule().fill(CalcTheme.digitKey))
                }
                .gridCellColumns(2)
                .frame(height: keySize)

                Button {
                    engine.inputDecimal()
                } label: {
                    Text(".")
                }
                .buttonStyle(keyStyle(fill: CalcTheme.digitKey, pressedFill: CalcTheme.digitKeyPressed, foreground: .white, keySize: keySize))
                .frame(height: keySize)

                operatorKey("=", keySize: keySize) { engine.equals() }
            }
        }
        .padding(.horizontal, Self.keypadPadding)
        .frame(maxWidth: Self.keypadMaxWidth)
    }

    private func scientificKeypad(keySize: CGFloat) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                scientificToggle(
                    "2nd",
                    isActive: scientificInverse,
                    keySize: keySize
                ) {
                    scientificInverse.toggle()
                }
                scientificToggle(
                    angleUnit == .radians ? "RAD" : "DEG",
                    isActive: false,
                    keySize: keySize
                ) {
                    angleUnit = angleUnit == .radians ? .degrees : .radians
                }
                scientificFunction("sin", .sine, keySize: keySize)
                scientificFunction("cos", .cosine, keySize: keySize)
                scientificFunction("tan", .tangent, keySize: keySize)
            }
            HStack(spacing: 8) {
                scientificFunction("ln", .naturalLog, keySize: keySize)
                scientificFunction("log", .commonLog, keySize: keySize)
                scientificFunction("√x", .squareRoot, keySize: keySize)
                scientificFunction("x²", .square, keySize: keySize)
                scientificFunction("1/x", .reciprocal, keySize: keySize)
            }
            HStack(spacing: 8) {
                scientificFunction("eˣ", .exponential, keySize: keySize)
                scientificFunction("10ˣ", .tenPower, keySize: keySize)
                Button {
                    engine.setOperation(.power)
                } label: {
                    Text("xʸ")
                }
                .buttonStyle(keyStyle(
                    fill: CalcTheme.operatorKey,
                    pressedFill: CalcTheme.operatorKeyPressed,
                    foreground: .white,
                    keySize: keySize
                ))
                .frame(maxWidth: .infinity)
                .frame(height: keySize)
                scientificConstant("π", value: .pi, keySize: keySize)
                scientificFunction("x!", .factorial, keySize: keySize)
            }
        }
        .frame(maxWidth: Self.keypadMaxWidth)
        .padding(.horizontal, Self.keypadPadding)
    }

    private func scientificToggle(
        _ title: String,
        isActive: Bool,
        keySize: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: max(14, keySize * 0.27), weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.6)
        }
        .buttonStyle(keyStyle(
            fill: isActive ? CalcTheme.operatorKey : CalcTheme.functionKey,
            pressedFill: CalcTheme.digitKeyPressed,
            foreground: isActive ? .white : .black,
            keySize: keySize
        ))
        .frame(maxWidth: .infinity)
        .frame(height: keySize)
    }

    private func scientificFunction(
        _ title: String,
        _ operation: CalculatorEngine.UnaryOperation,
        keySize: CGFloat
    ) -> some View {
        Button {
            engine.applyUnary(operation, inverse: scientificInverse, angleUnit: angleUnit)
        } label: {
            Text(scientificTitle(title, operation: operation))
                .font(.system(size: max(14, keySize * 0.27), weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.55)
        }
        .buttonStyle(keyStyle(
            fill: CalcTheme.functionKey,
            pressedFill: CalcTheme.digitKeyPressed,
            foreground: .black,
            keySize: keySize
        ))
        .frame(maxWidth: .infinity)
        .frame(height: keySize)
    }

    private func scientificTitle(
        _ title: String,
        operation: CalculatorEngine.UnaryOperation
    ) -> String {
        guard scientificInverse else { return title }
        switch operation {
        case .sine: return "sin⁻¹"
        case .cosine: return "cos⁻¹"
        case .tangent: return "tan⁻¹"
        case .squareRoot: return "∛x"
        case .square: return "√x"
        case .exponential: return "ln"
        case .tenPower: return "log"
        case .naturalLog: return "eˣ"
        case .commonLog: return "10ˣ"
        default: return title
        }
    }

    private func scientificConstant(
        _ title: String,
        value: Double,
        keySize: CGFloat
    ) -> some View {
        Button {
            engine.inputConstant(value)
        } label: {
            Text(title)
        }
        .buttonStyle(keyStyle(
            fill: CalcTheme.functionKey,
            pressedFill: CalcTheme.digitKeyPressed,
            foreground: .black,
            keySize: keySize
        ))
        .frame(maxWidth: .infinity)
        .frame(height: keySize)
    }

    private func keyFontSize(_ keySize: CGFloat) -> CGFloat {
        max(26, keySize * 0.42)
    }

    private func keyStyle(fill: Color, pressedFill: Color, foreground: Color, keySize: CGFloat) -> CalcKeyStyle {
        CalcKeyStyle(
            fill: fill,
            pressedFill: pressedFill,
            foreground: foreground,
            fontSize: keyFontSize(keySize)
        )
    }

    private func clearOrMemoryKey(keySize: CGFloat) -> some View {
        Text("C")
            .font(.system(size: keyFontSize(keySize), weight: .medium, design: .rounded))
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Circle().fill(CalcTheme.functionKey))
            .frame(height: keySize)
            .contentShape(Circle())
            .gesture(
                LongPressGesture(minimumDuration: 0.9)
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

    private func digitKey(_ d: String, keySize: CGFloat) -> some View {
        Button { engine.inputDigit(d) } label: { Text(d) }
            .buttonStyle(keyStyle(fill: CalcTheme.digitKey, pressedFill: CalcTheme.digitKeyPressed, foreground: .white, keySize: keySize))
            .frame(height: keySize)
    }

    private func functionKey(_ title: String, keySize: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }
            .buttonStyle(keyStyle(fill: CalcTheme.functionKey, pressedFill: CalcTheme.digitKeyPressed, foreground: .black, keySize: keySize))
            .frame(height: keySize)
    }

    private func operatorKey(_ title: String, keySize: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }
            .buttonStyle(keyStyle(fill: CalcTheme.operatorKey, pressedFill: CalcTheme.operatorKeyPressed, foreground: .white, keySize: keySize))
            .frame(height: keySize)
    }

    private var memorySheet: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { dismissMemorySheet() }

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
                    Button("Cancel") { dismissMemorySheet() }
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
            .offset(y: sheetDragOffset)
            // Default minimumDistance keeps taps on the field and buttons working.
            .gesture(
                DragGesture()
                    .onChanged { value in
                        sheetDragOffset = max(0, value.translation.height)
                    }
                    .onEnded { value in
                        let flicked = value.predictedEndTranslation.height > 160
                        if value.translation.height > 90 || flicked {
                            dismissMemorySheet()
                        } else {
                            withAnimation(CalcTheme.spring) { sheetDragOffset = 0 }
                        }
                    }
            )
        }
    }

    private func dismissMemorySheet() {
        withAnimation(CalcTheme.softSpring) {
            showMemoryEntry = false
            sheetDragOffset = 0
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
