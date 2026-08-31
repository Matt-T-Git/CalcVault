import SwiftUI
import UIKit

enum CalcAccessibility {
    static func announce(_ message: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: message)
    }
}

enum CalcAccessibilityID {
    static let calculatorDisplay = "calculator.display"
    static let calculatorMemory = "calculator.memory"
    static let calculatorUnlock = "calculator.unlock"
    static let vaultLock = "vault.lock"
    static let vaultSettings = "vault.settings"
    static let vaultImport = "vault.import"
    static let vaultSlideshow = "vault.slideshow"
}

enum CalcTheme {
    static let displayBackground = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let keypadBackground = Color(red: 0.05, green: 0.05, blue: 0.06)
    static let digitKey = Color(red: 0.20, green: 0.20, blue: 0.22)
    static let digitKeyPressed = Color(red: 0.35, green: 0.35, blue: 0.38)
    static let functionKey = Color(red: 0.52, green: 0.52, blue: 0.55)
    static let utilityKey = Color(red: 0.91, green: 0.91, blue: 0.93)
    static let scientificKey = Color(red: 0.45, green: 0.45, blue: 0.48)
    static let operatorKey = Color(red: 1.0, green: 0.58, blue: 0.0)
    static let operatorKeyPressed = Color(red: 1.0, green: 0.72, blue: 0.35)
    static let displayText = Color.white
    static let secondaryText = Color.white.opacity(0.75)

    static let vaultBackground = Color(red: 0.06, green: 0.07, blue: 0.09)
    static let vaultCard = Color(red: 0.12, green: 0.13, blue: 0.16)
    static let vaultAccent = Color(red: 1.0, green: 0.58, blue: 0.0)
    static let vaultSecondary = Color(red: 0.68, green: 0.71, blue: 0.78)

    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.78)
    static let softSpring = Animation.spring(response: 0.45, dampingFraction: 0.86)
}

/// Maps the operator glyphs used as key titles to their SF Symbol equivalents so the
/// operator keys share stroke weight and optical alignment with the symbol-based keys.
enum CalcOperatorSymbol {
    private static let names: [String: String] = [
        "÷": "divide",
        "×": "multiply",
        "−": "minus",
        "+": "plus",
        "=": "equal",
        "%": "percent"
    ]

    static func name(for title: String) -> String? {
        names[title]
    }
}

struct CalcKeyStyle: ButtonStyle {
    let fill: Color
    let pressedFill: Color
    let foreground: Color
    var fontSize: CGFloat = 32
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var accessibilityContrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(
                size: dynamicTypeSize.isAccessibilitySize ? fontSize * 1.12 : fontSize,
                weight: .medium,
                design: .rounded
            ))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Circle()
                    .fill(configuration.isPressed ? pressedFill : fill)
            )
            .overlay {
                if accessibilityContrast == .increased {
                    Circle().stroke(.white.opacity(0.45), lineWidth: 1)
                }
            }
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.94 : 1))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
