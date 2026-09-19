import SwiftUI
import UIKit

enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case dark
    case light
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: String(localized: "Dark")
        case .light: String(localized: "Light")
        case .system: String(localized: "System")
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }

    func resolvedColorScheme(system: ColorScheme) -> ColorScheme {
        preferredColorScheme ?? system
    }
}

enum AppAccent: String, CaseIterable, Identifiable, Sendable {
    case orange
    case red
    case blue
    case teal
    case green
    case purple
    case pink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .orange: String(localized: "Orange")
        case .red: String(localized: "Red")
        case .blue: String(localized: "Blue")
        case .teal: String(localized: "Teal")
        case .green: String(localized: "Green")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        }
    }

    var swatch: Color {
        Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    var pressed: Color {
        Color(red: pressedRGB.red, green: pressedRGB.green, blue: pressedRGB.blue)
    }

    /// Text and symbols drawn on the accent fill.
    var foreground: Color {
        switch self {
        case .orange, .teal, .green: .black
        case .red, .blue, .purple, .pink: .white
        }
    }

    /// Primary (orange) uses the default catalog icon. Others use `AppIcon` + title.
    var alternateIconName: String? {
        switch self {
        case .orange: nil
        case .red: "AppIconRed"
        case .blue: "AppIconBlue"
        case .teal: "AppIconTeal"
        case .green: "AppIconGreen"
        case .purple: "AppIconPurple"
        case .pink: "AppIconPink"
        }
    }

    var usesDarkGlyphOnIcon: Bool {
        switch self {
        case .orange, .teal, .green: true
        case .red, .blue, .purple, .pink: false
        }
    }

    var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .orange: (1.0, 0.58, 0.0)
        case .red: (0.86, 0.16, 0.18)
        case .blue: (0.20, 0.50, 1.0)
        case .teal: (0.10, 0.74, 0.68)
        case .green: (0.22, 0.74, 0.35)
        case .purple: (0.69, 0.36, 0.92)
        case .pink: (1.0, 0.22, 0.48)
        }
    }

    var pressedRGB: (red: Double, green: Double, blue: Double) {
        switch self {
        case .orange: (1.0, 0.72, 0.35)
        case .red: (1.0, 0.36, 0.36)
        case .blue: (0.42, 0.64, 1.0)
        case .teal: (0.28, 0.84, 0.78)
        case .green: (0.38, 0.84, 0.48)
        case .purple: (0.80, 0.54, 1.0)
        case .pink: (1.0, 0.42, 0.62)
        }
    }
}

enum AppearancePreferenceKey {
    static let appearance = "appearance.mode"
    static let accent = "appearance.accent"
    static let appIcon = "appearance.appIcon"
}

@MainActor
@Observable
final class AppearancePreferences {
    var appearance: AppAppearance {
        didSet { persist() }
    }

    var accent: AppAccent {
        didSet { persist() }
    }

    var appIcon: AppAccent {
        didSet { persist() }
    }

    @ObservationIgnored
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = AppAppearance(rawValue: defaults.string(forKey: AppearancePreferenceKey.appearance) ?? "") ?? .dark
        accent = AppAccent(rawValue: defaults.string(forKey: AppearancePreferenceKey.accent) ?? "") ?? .orange
        appIcon = AppAccent(rawValue: defaults.string(forKey: AppearancePreferenceKey.appIcon) ?? "") ?? .orange
    }

    func theme(system: ColorScheme) -> CalcTheme {
        CalcTheme(
            colorScheme: appearance.resolvedColorScheme(system: system),
            accent: accent
        )
    }

    private func persist() {
        defaults.set(appearance.rawValue, forKey: AppearancePreferenceKey.appearance)
        defaults.set(accent.rawValue, forKey: AppearancePreferenceKey.accent)
        defaults.set(appIcon.rawValue, forKey: AppearancePreferenceKey.appIcon)
    }
}

struct PreferredAppearanceModifier: ViewModifier {
    @Bindable var preferences: AppearancePreferences
    @Environment(\.colorScheme) private var systemColorScheme

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(preferences.appearance.preferredColorScheme)
            .environment(\.calcTheme, preferences.theme(system: systemColorScheme))
            .modifier(ForcedColorSchemeModifier(scheme: preferences.appearance.preferredColorScheme))
            .tint(preferences.accent.swatch)
            .background {
                InterfaceStyleBridge(
                    style: preferences.appearance.userInterfaceStyle,
                    tint: UIColor(preferences.accent.swatch)
                )
            }
            .task {
                await AppIconSwitcher.synchronize(to: preferences.appIcon)
            }
    }
}

struct ForcedColorSchemeModifier: ViewModifier {
    var scheme: ColorScheme?

    func body(content: Content) -> some View {
        if let scheme {
            content.environment(\.colorScheme, scheme)
        } else {
            content
        }
    }
}

extension CalcTheme {
    static func stored(in defaults: UserDefaults = .standard, system: ColorScheme) -> CalcTheme {
        let appearance = AppAppearance(rawValue: defaults.string(forKey: AppearancePreferenceKey.appearance) ?? "") ?? .dark
        let accent = AppAccent(rawValue: defaults.string(forKey: AppearancePreferenceKey.accent) ?? "") ?? .orange
        return CalcTheme(
            colorScheme: appearance.resolvedColorScheme(system: system),
            accent: accent
        )
    }
}
