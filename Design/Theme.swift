import SwiftUI
import UIKit

@MainActor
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
    static let vaultIntro = "vault.intro"
    static let vaultIntroSkip = "vault.intro.skip"
    static let vaultIntroContinue = "vault.intro.continue"
    static let vaultIntroGetStarted = "vault.intro.getStarted"
    static let vaultTour = "settings.vaultTour"
    static let calculatorShortcuts = "settings.calculatorShortcuts"
    static let settingsDecoy = "settings.decoy"
    static let settingsPanic = "settings.panic"
    static let settingsSlideshows = "settings.slideshows"
    static let settingsClipboard = "settings.clipboard"
    static let vaultFavourites = "vault.favourites"
    static let vaultSelect = "vault.select"
    static let vaultMediaTabs = "vault.mediaTabs"
    static let calculatorCoach = "calculator.coach"
    static let calculatorCoachSkip = "calculator.coach.skip"
    static let calculatorCoachContinue = "calculator.coach.continue"
    static let calculatorCoachGetStarted = "calculator.coach.getStarted"
}

struct CalcTheme: Equatable {
    var colorScheme: ColorScheme
    var accent: AppAccent

    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.78)
    static let softSpring = Animation.spring(response: 0.45, dampingFraction: 0.86)
    static let tourSpring = Animation.spring(response: 0.58, dampingFraction: 0.62)
    static let tourSoftSpring = Animation.spring(response: 0.74, dampingFraction: 0.70)
    static let darkDefault = CalcTheme(colorScheme: .dark, accent: .orange)

    private var isDark: Bool { colorScheme == .dark }

    var displayBackground: Color {
        isDark
            ? Color(red: 0.07, green: 0.07, blue: 0.08)
            : Color(red: 0.95, green: 0.95, blue: 0.97)
    }

    var keypadBackground: Color {
        isDark
            ? Color(red: 0.05, green: 0.05, blue: 0.06)
            : Color(red: 0.90, green: 0.90, blue: 0.92)
    }

    var digitKey: Color {
        isDark
            ? Color(red: 0.20, green: 0.20, blue: 0.22)
            : Color(red: 1.0, green: 1.0, blue: 1.0)
    }

    var digitKeyPressed: Color {
        isDark
            ? Color(red: 0.35, green: 0.35, blue: 0.38)
            : Color(red: 0.84, green: 0.84, blue: 0.86)
    }

    var functionKey: Color {
        isDark
            ? Color(red: 0.52, green: 0.52, blue: 0.55)
            : Color(red: 0.78, green: 0.78, blue: 0.80)
    }

    var utilityKey: Color {
        isDark
            ? Color(red: 0.91, green: 0.91, blue: 0.93)
            : Color(red: 0.82, green: 0.82, blue: 0.84)
    }

    var scientificKey: Color {
        isDark
            ? Color(red: 0.45, green: 0.45, blue: 0.48)
            : Color(red: 0.78, green: 0.78, blue: 0.80)
    }

    var operatorKey: Color { accent.swatch }
    var operatorKeyPressed: Color { accent.pressed }
    var vaultAccent: Color { accent.swatch }
    var accentForeground: Color { accent.foreground }

    var displayText: Color {
        isDark ? Color.white : Color(red: 0.10, green: 0.10, blue: 0.12)
    }

    var secondaryText: Color {
        isDark
            ? Color.white.opacity(0.75)
            : Color(red: 0.36, green: 0.38, blue: 0.42)
    }

    var primaryText: Color { displayText }

    var vaultBackground: Color {
        isDark
            ? Color(red: 0.06, green: 0.07, blue: 0.09)
            : Color(red: 0.94, green: 0.94, blue: 0.96)
    }

    var vaultCard: Color {
        isDark
            ? Color(red: 0.12, green: 0.13, blue: 0.16)
            : Color(red: 1.0, green: 1.0, blue: 1.0)
    }

    var vaultSecondary: Color {
        isDark
            ? Color(red: 0.68, green: 0.71, blue: 0.78)
            : Color(red: 0.36, green: 0.38, blue: 0.42)
    }

    var digitKeyForeground: Color { isDark ? .white : primaryText }
    var utilityKeyForeground: Color { .black }
    var scientificKeyForeground: Color { .black }
    var onDigitKey: Color { digitKeyForeground }

    var hairline: Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)
    }

    var contrastStroke: Color {
        isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.40)
    }

    var chipInactiveFill: Color {
        isDark ? Color.black.opacity(0.55) : Color.black.opacity(0.12)
    }

    var selectionOverlay: Color {
        isDark ? Color.white.opacity(0.2) : Color.black.opacity(0.12)
    }

    var optionRowFill: Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
    }

    var optionRowPressedFill: Color {
        isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.10)
    }
}

private struct CalcThemeKey: EnvironmentKey {
    static let defaultValue = CalcTheme.darkDefault
}

extension EnvironmentValues {
    var calcTheme: CalcTheme {
        get { self[CalcThemeKey.self] }
        set { self[CalcThemeKey.self] = newValue }
    }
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

enum CalcDynamicType {
    static func scaled(_ size: CGFloat, relativeTo textStyle: UIFont.TextStyle = .body) -> CGFloat {
        UIFontMetrics(forTextStyle: textStyle).scaledValue(for: size)
    }

    static func roundedFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        relativeTo textStyle: UIFont.TextStyle = .body
    ) -> Font {
        .system(size: scaled(size, relativeTo: textStyle), weight: weight, design: .rounded)
    }
}

extension View {
    func calcDialogWidth(_ compactMax: CGFloat = 330) -> some View {
        modifier(CalcDialogWidthModifier(compactMax: compactMax))
    }

    func calcEscapeAction(_ action: @escaping () -> Void) -> some View {
        accessibilityAction(.escape, action)
    }

    @ViewBuilder
    func accessibilityAction(
        named name: LocalizedStringKey,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        if enabled {
            self.accessibilityAction(named: name, action)
        } else {
            self
        }
    }
}

private struct CalcDialogWidthModifier: ViewModifier {
    var compactMax: CGFloat
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        content.frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : compactMax)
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
    @Environment(\.calcTheme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(
                size: CalcDynamicType.scaled(fontSize, relativeTo: .title2),
                weight: .medium,
                design: .rounded
            ))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.5 : 0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Circle()
                    .fill(configuration.isPressed ? pressedFill : fill)
            )
            .overlay {
                if accessibilityContrast == .increased {
                    Circle().stroke(theme.contrastStroke, lineWidth: 1)
                }
            }
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.94 : 1))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
