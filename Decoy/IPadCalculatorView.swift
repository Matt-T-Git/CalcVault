import SwiftUI
import LocalAuthentication

/// A spacious iPad calculator layout. The iPhone layout remains in
/// `IPhoneCalculatorView`; `CalculatorView` selects this view by device idiom.
struct IPadCalculatorView: View {
    private static let landscapeScientificScale: CGFloat = 1.04
    private static let standardHorizontalSpacing: CGFloat = 28
    private static let scientificHorizontalSpacing: CGFloat = 16
    private static let scientificVerticalSpacing: CGFloat = 10
    private static let keypadSectionSpacing: CGFloat = 20
    private static let landscapePanelSpacing: CGFloat = 24

    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @State private var engine = CalculatorEngine()
    @State private var showMemoryEntry = false
    @State private var memoryPassword = ""
    @State private var errorText: String?
    @State private var biometricErrorText: String?
    @State private var biometricAvailable = false
    @State private var scientificInverse = false
    @State private var angleUnit: CalculatorEngine.AngleUnit = .radians
    @State private var powerOperationActive = false
    @FocusState private var memoryCodeFocused: Bool
    @AccessibilityFocusState private var memoryFocus: MemoryFocus?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private enum MemoryFocus: Hashable {
        case code
    }

    var body: some View {
        ZStack {
            theme.keypadBackground.ignoresSafeArea()

            GeometryReader { geometry in
                let landscape = geometry.size.width > geometry.size.height
                if landscape {
                    landscapeLayout(size: geometry.size)
                } else {
                    portraitLayout(size: geometry.size)
                }
            }
            .accessibilityHidden(showMemoryEntry)

            if showMemoryEntry {
                memorySheet
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : CalcTheme.softSpring, value: showMemoryEntry)
        .onAppear { checkBiometrics() }
    }

    private func landscapeLayout(size: CGSize) -> some View {
        let surfaceWidth = min(size.width - 48, 1120)
        let displayHeight: CGFloat = session.scientificModeEnabled ? 180 : 170
        let keypadHeight = size.height - displayHeight - 72
        let keySize = landscapeKeySize(width: surfaceWidth, height: keypadHeight)
        let keypadWidth = landscapeKeypadWidth(keySize: keySize)

        return VStack(spacing: 24) {
            landscapeDisplayPanel
                .frame(width: keypadWidth, height: displayHeight, alignment: .center)

            if session.scientificModeEnabled {
                HStack(alignment: .top, spacing: Self.landscapePanelSpacing) {
                    scientificKeypad(keySize: max(44, keySize * Self.landscapeScientificScale))
                    keypad(keySize: keySize)
                }
                .environment(\.layoutDirection, .leftToRight)
            } else {
                keypad(keySize: keySize)
                    .environment(\.layoutDirection, .leftToRight)
            }
        }
        .frame(width: surfaceWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 24)
    }

    private func landscapeKeypadWidth(keySize: CGFloat) -> CGFloat {
        let standardWidth = keySize * 4 + Self.standardHorizontalSpacing * 3
        guard session.scientificModeEnabled else { return standardWidth }

        let scientificSize = max(44, keySize * Self.landscapeScientificScale)
        let scientificWidth = scientificSize * 5 + Self.scientificHorizontalSpacing * 4
        return scientificWidth + Self.landscapePanelSpacing + standardWidth
    }

    private func portraitLayout(size: CGSize) -> some View {
        let surfaceWidth = min(size.width - 48, 900)
        let keySize = portraitKeySize(width: surfaceWidth, height: size.height)

        return VStack(spacing: 24) {
            displayPanel
                .frame(width: surfaceWidth)
                .frame(minHeight: 180, maxHeight: 260, alignment: .center)
            keypadPanel(keySize: keySize)
                .frame(width: surfaceWidth)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.horizontal, 24)
        .padding(.bottom, 28)
    }

    private func landscapeKeySize(width: CGFloat, height: CGFloat) -> CGFloat {
        let vertical = (height - 4 * 24) / 5
        let horizontal: CGFloat
        if session.scientificModeEnabled {
            // Scientific and standard keys sit side by side on iPad landscape.
            let fixedWidth = Self.landscapePanelSpacing
                + Self.standardHorizontalSpacing * 3
                + Self.scientificHorizontalSpacing * 4
            horizontal = (width - fixedWidth) / (4 + 5 * Self.landscapeScientificScale)
        } else {
            horizontal = (width - Self.standardHorizontalSpacing * 3) / 4
        }
        return min(150, max(64, min(horizontal, vertical)))
    }

    private func portraitScientificKeySize(for standardKeySize: CGFloat) -> CGFloat {
        let standardWidth = standardKeySize * 4 + Self.standardHorizontalSpacing * 3
        return max(44, (standardWidth - Self.scientificHorizontalSpacing * 4) / 5)
    }

    private func portraitKeySize(width: CGFloat, height: CGFloat) -> CGFloat {
        let horizontal = (width - Self.standardHorizontalSpacing * 3) / 4
        let availableHeight = height - 230 - 24
        let vertical: CGFloat
        if session.scientificModeEnabled {
            let fixedHeight = 5 * Self.scientificVerticalSpacing
                + 4 * 24
                + Self.keypadSectionSpacing
            vertical = (availableHeight - fixedHeight) / (5 + 5 * 0.80)
        } else {
            vertical = (availableHeight - 4 * 24) / 5
        }
        return min(150, max(64, min(horizontal, vertical)))
    }

    @ScaledMetric(relativeTo: .largeTitle) private var displayFontRegular = 132.0
    @ScaledMetric(relativeTo: .largeTitle) private var displayFontCompact = 90.0
    @ScaledMetric(relativeTo: .title2) private var expressionFontSize = 24.0

    private var displayFontSize: CGFloat {
        let raw = engine.display.count > 12 ? displayFontCompact : displayFontRegular
        return min(raw, 120)
    }

    private var display: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if !engine.expressionHint.isEmpty {
                Text(engine.expressionHint)
                    .font(.system(size: expressionFontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            Text(engine.display)
                .font(.system(size: displayFontSize, weight: .light, design: .rounded))
                .foregroundStyle(theme.displayText)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, alignment: .trailing)

            if let biometricErrorText {
                Text(biometricErrorText)
                    .font(.body)
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Calculator display")
        .accessibilityValue(engine.display)
        .accessibilityHint("Shows the current calculation.")
        .accessibilityIdentifier(CalcAccessibilityID.calculatorDisplay)
        .accessibilityAction(named: "Unlock with biometrics") {
            guard session.isSetup, session.biometricsEnabled, biometricAvailable else { return }
            Task { await unlockBiometric() }
        }
        .gesture(
            LongPressGesture(minimumDuration: 0.9)
                .onEnded { _ in
                    guard session.isSetup, session.biometricsEnabled, biometricAvailable else { return }
                    Task { await unlockBiometric() }
                }
        )
    }

    private var displayPanel: some View {
        display
            .padding(.horizontal, 24)
            .padding(.vertical, 28)
            .background(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(theme.displayBackground)
            )
    }

    private var landscapeDisplayPanel: some View {
        display
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(theme.displayBackground)
            )
    }

    private func keypadPanel(keySize: CGFloat) -> some View {
        VStack(spacing: Self.keypadSectionSpacing) {
            if session.scientificModeEnabled {
                scientificKeypad(keySize: portraitScientificKeySize(for: keySize))
            }
            keypad(keySize: keySize)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func scientificKeypad(keySize: CGFloat) -> some View {
        VStack(spacing: Self.scientificVerticalSpacing) {
            scientificRow(keySize: keySize) {
                scientificToggle("2nd", isActive: scientificInverse, keySize: keySize) {
                    scientificInverse.toggle()
                }
                scientificToggle(angleUnit == .radians ? "RAD" : "DEG", isActive: false, keySize: keySize) {
                    angleUnit = angleUnit == .radians ? .degrees : .radians
                }
                scientificFunction("sin", .sine, keySize: keySize)
                scientificFunction("cos", .cosine, keySize: keySize)
                scientificFunction("tan", .tangent, keySize: keySize)
            }
            scientificRow(keySize: keySize) {
                scientificFunction("ln", .naturalLog, keySize: keySize)
                scientificFunction("log", .commonLog, keySize: keySize)
                scientificFunction("√x", .squareRoot, keySize: keySize)
                scientificFunction("x²", .square, keySize: keySize)
                scientificFunction("1/x", .reciprocal, keySize: keySize)
            }
            scientificRow(keySize: keySize) {
                scientificFunction("eˣ", .exponential, keySize: keySize)
                scientificFunction("10ˣ", .tenPower, keySize: keySize)
                Button {
                    engine.setOperation(.power)
                    powerOperationActive = true
                } label: {
                    Text("xʸ")
                }
                .buttonStyle(scientificStyle(fill: powerOperationActive ? theme.operatorKey : theme.scientificKey, keySize: keySize, foreground: powerOperationActive ? theme.accentForeground : theme.scientificKeyForeground))
                .frame(width: keySize, height: keySize)
                scientificConstant("π", value: .pi, keySize: keySize)
                scientificFunction("x!", .factorial, keySize: keySize)
            }
            scientificRow(keySize: keySize) {
                scientificFunction("x³", .cube, keySize: keySize)
                scientificFunction("∛x", .cubeRoot, keySize: keySize)
                scientificFunction("sinh", .hyperbolicSine, keySize: keySize)
                scientificFunction("cosh", .hyperbolicCosine, keySize: keySize)
                scientificFunction("tanh", .hyperbolicTangent, keySize: keySize)
            }
            scientificRow(keySize: keySize) {
                scientificConstant("e", value: Foundation.exp(1), keySize: keySize)
                scientificFunction("abs", .absolute, keySize: keySize)
                scientificExponentKey(keySize: keySize)
                scientificRandomKey(keySize: keySize)
                scientificModuloKey(keySize: keySize)
            }
        }
    }

    private func scientificRow<Content: View>(keySize: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: Self.scientificHorizontalSpacing, content: content)
    }

    private func keypad(keySize: CGFloat) -> some View {
        let spacing = Self.standardHorizontalSpacing
        return Grid(horizontalSpacing: spacing, verticalSpacing: rowSpacing(keySize: keySize)) {
            GridRow {
                clearOrMemoryKey(keySize: keySize)
                plusMinusKey(keySize: keySize)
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
                digitKey("0", keySize: keySize)

                Button {
                    powerOperationActive = false
                    engine.inputDecimal()
                } label: {
                    Text(".")
                }
                .buttonStyle(keyStyle(fill: theme.digitKey, foreground: theme.digitKeyForeground, keySize: keySize))
                .frame(width: keySize, height: keySize)

                backspaceKey(keySize: keySize)
                operatorKey("=", keySize: keySize) { engine.equals() }
            }
        }
    }

    private func rowSpacing(keySize: CGFloat) -> CGFloat {
        min(max(keySize * 0.17, 14), 24)
    }

    private func scientificToggle(_ title: String, isActive: Bool, keySize: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
        }
        .buttonStyle(scientificStyle(fill: isActive ? theme.operatorKey : theme.scientificKey, keySize: keySize, foreground: isActive ? theme.accentForeground : theme.scientificKeyForeground))
        .frame(width: keySize, height: keySize)
        .accessibilityLabel(title)
        .accessibilityValue(isActive ? "On" : "Off")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .overlay {
            if isActive && differentiateWithoutColor {
                Circle().stroke(.black, lineWidth: 2)
            }
        }
    }

    private func scientificFunction(_ title: String, _ operation: CalculatorEngine.UnaryOperation, keySize: CGFloat) -> some View {
        Button {
            engine.applyUnary(operation, inverse: scientificInverse, angleUnit: angleUnit)
        } label: {
            Text(scientificTitle(title, operation: operation))
        }
        .buttonStyle(scientificStyle(fill: theme.scientificKey, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityIdentifier("calculator.scientific.\(title)")
    }

    private func scientificConstant(_ title: String, value: Double, keySize: CGFloat) -> some View {
        Button {
            engine.inputConstant(value)
        } label: {
            Text(title)
        }
        .buttonStyle(scientificStyle(fill: theme.scientificKey, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityIdentifier("calculator.constant.\(title)")
    }

    private func scientificExponentKey(keySize: CGFloat) -> some View {
        Button {
            engine.inputExponent()
        } label: {
            Text("EE")
        }
        .buttonStyle(scientificStyle(fill: theme.scientificKey, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityLabel("Scientific exponent")
        .accessibilityIdentifier("calculator.scientific.EE")
    }

    private func scientificRandomKey(keySize: CGFloat) -> some View {
        Button {
            engine.random()
        } label: {
            Text("Rand")
        }
        .buttonStyle(scientificStyle(fill: theme.scientificKey, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityLabel("Random number")
        .accessibilityIdentifier("calculator.scientific.Rand")
    }

    private func scientificModuloKey(keySize: CGFloat) -> some View {
        Button {
            powerOperationActive = false
            engine.setOperation(.modulo)
        } label: {
            Text("mod")
        }
        .buttonStyle(scientificStyle(fill: theme.scientificKey, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityLabel("Modulus")
        .accessibilityIdentifier("calculator.scientific.mod")
    }

    private func scientificTitle(_ title: String, operation: CalculatorEngine.UnaryOperation) -> String {
        guard scientificInverse else { return title }
        switch operation {
        case .sine: return "sin⁻¹"
        case .cosine: return "cos⁻¹"
        case .tangent: return "tan⁻¹"
        case .squareRoot: return "∛x"
        case .square: return "√x"
        case .cubeRoot: return "x³"
        case .cube: return "∛x"
        case .exponential: return "ln"
        case .tenPower: return "log"
        case .naturalLog: return "eˣ"
        case .commonLog: return "10ˣ"
        case .hyperbolicSine: return "sinh⁻¹"
        case .hyperbolicCosine: return "cosh⁻¹"
        case .hyperbolicTangent: return "tanh⁻¹"
        default: return title
        }
    }

    private func keyStyle(fill: Color, foreground: Color, keySize: CGFloat) -> CalcKeyStyle {
        CalcKeyStyle(
            fill: fill,
            pressedFill: theme.digitKeyPressed,
            foreground: foreground,
            fontSize: max(28, keySize * 0.42)
        )
    }

    private func scientificStyle(fill: Color, keySize: CGFloat, foreground: Color? = nil) -> CalcKeyStyle {
        CalcKeyStyle(
            fill: fill,
            pressedFill: theme.digitKeyPressed,
            foreground: foreground ?? theme.scientificKeyForeground,
            fontSize: max(16, keySize * 0.28)
        )
    }

    private func clearOrMemoryKey(keySize: CGFloat) -> some View {
        Button {
            engine.clearButtonPressed()
            powerOperationActive = false
        } label: {
            Text(engine.clearButtonTitle)
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: engine.clearButtonTitle)
        }
        .buttonStyle(keyStyle(fill: theme.utilityKey, foreground: theme.utilityKeyForeground, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .contentShape(Circle())
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.9)
                .onEnded { _ in openMemoryEntry() }
        )
        .accessibilityLabel(session.isSetup ? "\(engine.clearButtonTitle) or open Memory" : "\(engine.clearButtonTitle) or set up Memory")
        .accessibilityHint("Double-tap to clear. Use the Open Memory action to access protected memory.")
        .accessibilityIdentifier(CalcAccessibilityID.calculatorMemory)
        .accessibilityAction(named: "Open Memory") {
            openMemoryEntry()
        }
        .vaultPopoverTip(
            CalculatorMemoryTip(),
            enabled: calculatorMemoryTipEnabled
        )
    }

    private func backspaceKey(keySize: CGFloat) -> some View {
        Button {
            powerOperationActive = false
            engine.backspace()
        } label: {
            Image(systemName: "delete.backward")
                .frame(width: keySize * 0.42, height: keySize * 0.42)
        }
        .buttonStyle(keyStyle(fill: theme.utilityKey, foreground: theme.utilityKeyForeground, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityLabel("Backspace")
        .accessibilityIdentifier("calculator.backspace")
    }

    private func plusMinusKey(keySize: CGFloat) -> some View {
        Button {
            engine.toggleSign()
        } label: {
            Image(systemName: "plus.forwardslash.minus")
        }
        .buttonStyle(keyStyle(fill: theme.utilityKey, foreground: theme.utilityKeyForeground, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Plus or minus")
        .accessibilityIdentifier("calculator.function.±")
    }

    private func digitKey(_ digit: String, keySize: CGFloat) -> some View {
        Button {
            powerOperationActive = false
            engine.inputDigit(digit)
        } label: {
            Text(digit)
        }
        .buttonStyle(keyStyle(fill: theme.digitKey, foreground: theme.digitKeyForeground, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityIdentifier("calculator.digit.\(digit)")
    }

    private func functionKey(_ title: String, keySize: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if let symbol = CalcOperatorSymbol.name(for: title) {
                Image(systemName: symbol)
            } else {
                Text(title)
            }
        }
        .buttonStyle(keyStyle(fill: theme.utilityKey, foreground: theme.utilityKeyForeground, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityLabel(title)
        .accessibilityIdentifier("calculator.function.\(title)")
    }

    private func operatorKey(_ title: String, keySize: CGFloat, action: @escaping () -> Void) -> some View {
        Button {
            powerOperationActive = false
            action()
        } label: {
            if let symbol = CalcOperatorSymbol.name(for: title) {
                Image(systemName: symbol)
            } else {
                Text(title)
            }
        }
        .buttonStyle(keyStyle(fill: theme.operatorKey, foreground: theme.accentForeground, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityLabel(title)
        .accessibilityIdentifier("calculator.operator.\(title)")
    }

    private var memorySheet: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture { dismissMemorySheet() }
                .accessibilityHidden(true)

            VStack(spacing: 20) {
                Text("Memory")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(theme.primaryText)

                SecureField("Enter code", text: $memoryPassword)
                    .vaultCodeField()
                    .font(.title3)
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 14).fill(theme.digitKey))
                    .foregroundStyle(theme.onDigitKey)
                    .focused($memoryCodeFocused)
                    .accessibilityFocused($memoryFocus, equals: .code)

                if let errorText {
                    Text(errorText)
                        .font(.body)
                        .foregroundStyle(.red)
                }

                HStack(spacing: 16) {
                    Button("Cancel") { dismissMemorySheet() }
                        .foregroundStyle(theme.secondaryText)

                    Button {
                        Task { await submitMemory() }
                    } label: {
                        Text(session.isSetup ? "Recall" : "Store")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Capsule().fill(theme.operatorKey))
                            .foregroundStyle(theme.accentForeground)
                    }
                    .disabled(memoryPassword.count < 8 || session.isBusy)
                }
            }
            .padding(32)
            .frame(maxWidth: 560)
            .background(RoundedRectangle(cornerRadius: 28).fill(theme.displayBackground))
            .padding(32)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .calcEscapeAction { dismissMemorySheet() }
        .task {
            memoryCodeFocused = true
            try? await Task.sleep(for: .milliseconds(100))
            memoryCodeFocused = true
            memoryFocus = .code
        }
    }

    private func dismissMemorySheet() {
        withAnimation(reduceMotion ? nil : CalcTheme.softSpring) {
            showMemoryEntry = false
            memoryPassword = ""
        }
    }

    private var calculatorMemoryTipEnabled: Bool {
        !session.isSetup
            && session.hasCompletedCalculatorCoach
            && !session.hasOpenedMemoryEntry
            && !session.isShowingCalculatorCoach
            && !showMemoryEntry
    }

    private func openMemoryEntry() {
        session.markMemoryEntryOpened()
        Haptics.warning()
        withAnimation(reduceMotion ? nil : CalcTheme.spring) {
            showMemoryEntry = true
            errorText = nil
            memoryPassword = ""
        }
    }

    private func submitMemory() async {
        errorText = nil
        do {
            if session.isSetup {
                try await session.unlock(password: memoryPassword)
            } else {
                session.beginSetup(with: memoryPassword)
                dismissMemorySheet()
                return
            }
            CalcAccessibility.announce("Memory unlocked")
            dismissMemorySheet()
        } catch {
            Haptics.error()
            errorText = error.localizedDescription
            CalcAccessibility.announce(error.localizedDescription)
        }
    }

    private func unlockBiometric() async {
        do {
            try await session.unlockWithBiometrics()
            biometricErrorText = nil
        } catch {
            Haptics.error()
            biometricErrorText = error.localizedDescription
            CalcAccessibility.announce(error.localizedDescription)
        }
    }

    private func checkBiometrics() {
        let context = LAContext()
        var error: NSError?
        biometricAvailable = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }
}
