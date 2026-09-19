import SwiftUI
import LocalAuthentication
import UIKit

struct CalculatorView: View {
    @ViewBuilder
    var body: some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            IPadCalculatorView()
        } else {
            IPhoneCalculatorView()
        }
    }
}

struct IPhoneCalculatorView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @State private var engine = CalculatorEngine()
    @State private var showMemoryEntry = false
    @State private var memoryPassword = ""
    @State private var errorText: String?
    @State private var biometricErrorText: String?
    @State private var biometricAvailable = false
    @State private var sheetDragOffset: CGFloat = 0
    @State private var scientificInverse = false
    @State private var angleUnit: CalculatorEngine.AngleUnit = .radians
    @State private var powerOperationActive = false
    @FocusState private var memoryCodeFocused: Bool
    @AccessibilityFocusState private var memoryAccessibilityFocus: MemoryAccessibilityElement?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private enum MemoryAccessibilityElement: Hashable {
        case title
        case code
    }

    var body: some View {
        ZStack {
            theme.keypadBackground.ignoresSafeArea()

            GeometryReader { geo in
                let keySize = keySize(for: geo.size)
                VStack(spacing: 10) {
                    // Leftover height goes to the readout, which hangs at its bottom edge so
                    // the number sits directly above the keys and no void opens up mid-screen.
                    if session.scientificModeEnabled {
                        display
                            .frame(height: scientificDisplayHeight(for: geo.size.height), alignment: .center)
                    } else {
                        display
                            .frame(height: standardDisplayHeight(for: geo.size.height), alignment: .center)
                    }

                    if session.scientificModeEnabled {
                        scientificKeypad(keySize: max(42, keySize * 0.9))
                            .padding(.bottom, Self.scientificKeypadGap)
                    }
                    
                    keypad(
                        keySize: keySize,
                        horizontalSpacing: session.scientificModeEnabled
                            ? standardKeySpacing(for: keySize)
                            : Self.keySpacing
                    )
                }
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.bottom, 10)
            .accessibilityHidden(showMemoryEntry)

            if showMemoryEntry {
                memorySheet
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : CalcTheme.softSpring, value: showMemoryEntry)
        .onAppear { checkBiometrics() }
    }

    @ScaledMetric(relativeTo: .largeTitle) private var displayFontRegular = 100.0
    @ScaledMetric(relativeTo: .largeTitle) private var displayFontCompact = 76.0
    @ScaledMetric(relativeTo: .title2) private var expressionFontSize = 22.0

    private var displayFontSize: CGFloat {
        let raw = engine.display.count > 9 ? displayFontCompact : displayFontRegular
        return min(raw, 96)
    }

    private static let keypadPadding: CGFloat = 12
    private static let keySpacing: CGFloat = 12
    private static let scientificKeypadGap: CGFloat = 6
    /// Stops keys becoming absurd on iPad, where the keypad is centred instead.
    private static let keypadMaxWidth: CGFloat = 460

    /// Keys are sized from the available width so they stay perfectly circular.
    private func keySize(for size: CGSize) -> CGFloat {
        let usableWidth = min(size.width, Self.keypadMaxWidth)
            - (Self.keypadPadding * 2)
            - (Self.keySpacing * 3)
        let rowCount: CGFloat = session.scientificModeEnabled ? 8 : 5
        let verticalSpacing: CGFloat = session.scientificModeEnabled ? 8 : 18
        let reservedDisplayHeight = session.scientificModeEnabled
            ? scientificDisplayHeight(for: size.height)
            : standardDisplayHeight(for: size.height)
        let usableHeight = size.height
            - reservedDisplayHeight
            - (verticalSpacing * (rowCount - 1))
            - (session.scientificModeEnabled ? Self.scientificKeypadGap : 0)
            - 10
        return min(84, max(42, min(usableWidth / 4, usableHeight / rowCount)))
    }

    private func scientificDisplayHeight(for height: CGFloat) -> CGFloat {
        min(150, max(90, height * 0.16))
    }

    private func standardDisplayHeight(for height: CGFloat) -> CGFloat {
        min(168, max(88, height * 0.22))
    }

    /// Rows breathe more than columns so the keypad covers the lower screen without
    /// stretching the keys into ovals.
    private func rowSpacing(keySize: CGFloat) -> CGFloat {
        let scale: CGFloat = session.scientificModeEnabled ? 0.18 : 0.30
        return min(max(keySize * scale, 10), session.scientificModeEnabled ? 18 : 30)
    }

    private func standardKeySpacing(for keySize: CGFloat) -> CGFloat {
        let scientificSize = max(42, keySize * 0.9)
        let scientificWidth = scientificSize * 5 + 8 * 4
        return max(Self.keySpacing, (scientificWidth - keySize * 4) / 3)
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
                .contentTransition(.numericText())

            if let biometricErrorText {
                Text(biometricErrorText)
                    .font(.footnote)
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: Self.keypadMaxWidth)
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
        // Hidden biometric trigger. Mirrors "hold AC to type your code", with nothing on
        // screen to hint that the readout is interactive.
        .gesture(
            LongPressGesture(minimumDuration: 0.9)
                .onEnded { _ in
                    guard session.isSetup, session.biometricsEnabled, biometricAvailable else { return }
                    Task { await unlockBiometric() }
                }
        )
    }

    private func keypad(keySize: CGFloat, horizontalSpacing: CGFloat) -> some View {
        Grid(horizontalSpacing: horizontalSpacing, verticalSpacing: rowSpacing(keySize: keySize)) {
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
                .buttonStyle(keyStyle(fill: theme.digitKey, pressedFill: theme.digitKeyPressed, foreground: theme.digitKeyForeground, keySize: keySize))
                .frame(width: keySize, height: keySize)

                backspaceKey(keySize: keySize)
                operatorKey("=", keySize: keySize) { engine.equals() }
            }
        }
        .padding(.horizontal, Self.keypadPadding)
        .frame(maxWidth: .infinity, alignment: .center)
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
                    powerOperationActive = true
                } label: {
                    Text("xʸ")
                }
                .buttonStyle(keyStyle(
                    fill: powerOperationActive ? theme.operatorKey : theme.scientificKey,
                    pressedFill: theme.operatorKeyPressed,
                    foreground: powerOperationActive ? theme.accentForeground : theme.scientificKeyForeground,
                    keySize: keySize,
                    fontSize: scientificFontSize(keySize)
                ))
                .frame(width: keySize, height: keySize)
                scientificConstant("π", value: .pi, keySize: keySize)
                scientificFunction("x!", .factorial, keySize: keySize)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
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
                .minimumScaleFactor(0.45)
                .lineLimit(1)
        }
        .buttonStyle(keyStyle(
            fill: isActive ? theme.operatorKey : theme.scientificKey,
            pressedFill: theme.digitKeyPressed,
            foreground: isActive ? theme.accentForeground : theme.scientificKeyForeground,
            keySize: keySize,
            fontSize: scientificFontSize(keySize)
        ))
        .frame(width: keySize, height: keySize)
        .accessibilityValue(isActive ? "On" : "Off")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .overlay {
            if isActive && differentiateWithoutColor {
                Circle().stroke(.black, lineWidth: 2)
            }
        }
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
                .minimumScaleFactor(0.45)
                .lineLimit(1)
        }
        .buttonStyle(keyStyle(
            fill: theme.scientificKey,
            pressedFill: theme.digitKeyPressed,
            foreground: theme.scientificKeyForeground,
            keySize: keySize,
            fontSize: scientificFontSize(keySize)
        ))
        .frame(width: keySize, height: keySize)
        .accessibilityIdentifier("calculator.scientific.\(title)")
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
            fill: theme.scientificKey,
            pressedFill: theme.digitKeyPressed,
            foreground: theme.scientificKeyForeground,
            keySize: keySize,
            fontSize: scientificFontSize(keySize)
        ))
        .frame(width: keySize, height: keySize)
        .accessibilityIdentifier("calculator.constant.\(title)")
    }

    private func keyFontSize(_ keySize: CGFloat) -> CGFloat {
        max(26, keySize * 0.42)
    }

    private func scientificFontSize(_ keySize: CGFloat) -> CGFloat {
        max(14, keySize * 0.28)
    }

    private func keyStyle(
        fill: Color,
        pressedFill: Color,
        foreground: Color,
        keySize: CGFloat,
        fontSize: CGFloat? = nil
    ) -> CalcKeyStyle {
        CalcKeyStyle(
            fill: fill,
            pressedFill: pressedFill,
            foreground: foreground,
            fontSize: fontSize ?? keyFontSize(keySize)
        )
    }

    private func clearOrMemoryKey(keySize: CGFloat) -> some View {
        Button {
            engine.clearButtonPressed()
            powerOperationActive = false
        } label: {
            Text(engine.clearButtonTitle)
                .font(.system(size: keyFontSize(keySize), weight: .medium, design: .rounded))
                .minimumScaleFactor(0.45)
                .lineLimit(1)
                .foregroundStyle(theme.utilityKeyForeground)
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: engine.clearButtonTitle)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Circle().fill(theme.utilityKey))
        }
        .buttonStyle(.plain)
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
            Image(systemName: "delete.left")
                .frame(width: keySize * 0.42, height: keySize * 0.42)
        }
        .buttonStyle(keyStyle(fill: theme.utilityKey, pressedFill: theme.digitKeyPressed, foreground: theme.utilityKeyForeground, keySize: keySize))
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
        .buttonStyle(keyStyle(fill: theme.utilityKey, pressedFill: theme.digitKeyPressed, foreground: theme.utilityKeyForeground, keySize: keySize))
        .frame(width: keySize, height: keySize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Plus or minus")
        .accessibilityIdentifier("calculator.function.±")
    }

    private func digitKey(_ d: String, keySize: CGFloat) -> some View {
        Button {
            powerOperationActive = false
            engine.inputDigit(d)
        } label: { Text(d) }
            .buttonStyle(keyStyle(fill: theme.digitKey, pressedFill: theme.digitKeyPressed, foreground: theme.digitKeyForeground, keySize: keySize))
            .frame(width: keySize, height: keySize)
            .accessibilityIdentifier("calculator.digit.\(d)")
    }

    private func functionKey(_ title: String, keySize: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if let symbol = CalcOperatorSymbol.name(for: title) {
                Image(systemName: symbol)
            } else {
                Text(title)
            }
        }
            .buttonStyle(keyStyle(fill: theme.utilityKey, pressedFill: theme.digitKeyPressed, foreground: theme.utilityKeyForeground, keySize: keySize))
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
            .buttonStyle(keyStyle(fill: theme.operatorKey, pressedFill: theme.operatorKeyPressed, foreground: theme.accentForeground, keySize: keySize))
            .frame(width: keySize, height: keySize)
            .accessibilityLabel(title)
            .accessibilityIdentifier("calculator.operator.\(title)")
    }

    private var memorySheet: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { dismissMemorySheet() }
                .accessibilityHidden(true)

            VStack(spacing: 16) {
                Capsule()
                    .fill(theme.secondaryText.opacity(0.45))
                    .frame(width: 40, height: 4)
                    .padding(.top, 10)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .frame(minHeight: 44)
                    .gesture(memorySheetDrag)

                Text("Memory")
                    .font(.system(.headline, design: .rounded).weight(.semibold))
                    .foregroundStyle(theme.primaryText)
                    .accessibilityFocused($memoryAccessibilityFocus, equals: .title)

                SecureField("Enter code", text: $memoryPassword)
                    .vaultCodeField()
                    .font(.system(.body, design: .rounded))
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 14).fill(theme.digitKey))
                    .foregroundStyle(theme.onDigitKey)
                    .padding(.horizontal)
                    .focused($memoryCodeFocused)
                    .accessibilityFocused($memoryAccessibilityFocus, equals: .code)

                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.red.opacity(0.9))
                }

                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(spacing: 12) {
                            memorySheetButtons
                        }
                    } else {
                        HStack(spacing: 12) {
                            memorySheetButtons
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 20)
            }
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(theme.displayBackground)
            )
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .offset(y: sheetDragOffset)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .calcEscapeAction { dismissMemorySheet() }
        .task {
            memoryCodeFocused = true
            try? await Task.sleep(for: .milliseconds(100))
            memoryCodeFocused = true
            memoryAccessibilityFocus = .code
        }
    }

    @ViewBuilder
    private var memorySheetButtons: some View {
        Button("Cancel") { dismissMemorySheet() }
            .foregroundStyle(theme.secondaryText)
            .frame(maxWidth: .infinity, minHeight: 44)

        Button {
            Task { await submitMemory() }
        } label: {
            Text(session.isSetup ? "Recall" : "Store")
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Capsule().fill(theme.operatorKey))
                .foregroundStyle(theme.accentForeground)
        }
        .disabled(memoryPassword.count < 8 || session.isBusy)
        .opacity(memoryPassword.count < 8 ? 0.5 : 1)
    }

    private var memorySheetDrag: some Gesture {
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
    }

    private func dismissMemorySheet() {
        withAnimation(reduceMotion ? nil : CalcTheme.softSpring) {
            showMemoryEntry = false
            sheetDragOffset = 0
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
                memoryPassword = ""
                CalcAccessibility.announce("Vault setup opened")
                withAnimation(reduceMotion ? nil : CalcTheme.spring) { showMemoryEntry = false }
                return
            }
            CalcAccessibility.announce(session.isSetup ? "Memory unlocked" : "Memory ready")
            withAnimation(reduceMotion ? nil : CalcTheme.spring) { showMemoryEntry = false }
            memoryPassword = ""
        } catch let error as SecurityError {
            Haptics.error()
            errorText = error.errorDescription
            CalcAccessibility.announce(error.errorDescription ?? "Unable to unlock memory")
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

#if DEBUG
/// Builds the session the calculator reads for layout, without unlocking anything. The vault
/// stays locked, so previews only ever exercise the decoy keypad.
private struct CalculatorPreviewHost: View {
    let scientificMode: Bool
    @State private var session = AppSession()

    var body: some View {
        CalculatorView()
            .environment(session)
            .onAppear { session.scientificModeEnabled = scientificMode }
    }
}

#Preview("Calculator") {
    CalculatorPreviewHost(scientificMode: false)
}

#Preview("Calculator — Scientific") {
    CalculatorPreviewHost(scientificMode: true)
}

#Preview("Calculator — Large Text") {
    CalculatorPreviewHost(scientificMode: false)
        .environment(\.dynamicTypeSize, .accessibility3)
}

#Preview("Calculator — Light") {
    CalculatorPreviewHost(scientificMode: false)
        .environment(\.calcTheme, CalcTheme(colorScheme: .light, accent: .orange))
        .environment(\.colorScheme, .light)
}
#endif
