import XCTest
@testable import Calc

@MainActor
final class AppearancePreferencesTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    // The async overloads inherit the class's @MainActor isolation. The
    // synchronous ones stay nonisolated because the superclass declares them
    // that way, which is what made these stored properties unreachable.
    override func setUp() async throws {
        try await super.setUp()
        suiteName = "appearance.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        try await super.tearDown()
    }

    func testDefaultsToDarkAndOrange() {
        let preferences = AppearancePreferences(defaults: defaults)

        XCTAssertEqual(preferences.appearance, .dark)
        XCTAssertEqual(preferences.accent, .orange)
        XCTAssertEqual(preferences.appIcon, .orange)
        XCTAssertEqual(preferences.appearance.preferredColorScheme, .dark)
    }

    func testPersistsAppearanceAndAccent() {
        let first = AppearancePreferences(defaults: defaults)
        first.appearance = .light
        first.accent = .teal
        first.appIcon = .pink

        let second = AppearancePreferences(defaults: defaults)
        XCTAssertEqual(second.appearance, .light)
        XCTAssertEqual(second.accent, .teal)
        XCTAssertEqual(second.appIcon, .pink)
        XCTAssertEqual(second.appearance.preferredColorScheme, .light)
    }

    func testInvalidStoredValuesFallBackToDefaults() {
        defaults.set("midnight", forKey: AppearancePreferenceKey.appearance)
        defaults.set("gold", forKey: AppearancePreferenceKey.accent)
        defaults.set("gold", forKey: AppearancePreferenceKey.appIcon)

        let preferences = AppearancePreferences(defaults: defaults)
        XCTAssertEqual(preferences.appearance, .dark)
        XCTAssertEqual(preferences.accent, .orange)
        XCTAssertEqual(preferences.appIcon, .orange)
    }

    func testSystemAppearanceDoesNotForceAColorScheme() {
        XCTAssertNil(AppAppearance.system.preferredColorScheme)
        XCTAssertEqual(AppAppearance.system.resolvedColorScheme(system: .light), .light)
        XCTAssertEqual(AppAppearance.system.resolvedColorScheme(system: .dark), .dark)
        XCTAssertEqual(AppAppearance.dark.userInterfaceStyle, .dark)
        XCTAssertEqual(AppAppearance.light.userInterfaceStyle, .light)
        XCTAssertEqual(AppAppearance.system.userInterfaceStyle, .unspecified)
    }

    func testEveryAccentHasASwatchAndForeground() {
        XCTAssertEqual(AppAccent.allCases.map(\.rawValue), ["orange", "red", "blue", "teal", "green", "purple", "pink"])
        for accent in AppAccent.allCases {
            XCTAssertFalse(accent.title.isEmpty)
            _ = accent.swatch
            _ = accent.pressed
            _ = accent.foreground
        }
        XCTAssertEqual(AppAccent.red.title, "Red")
        XCTAssertEqual(AppAccent.red.foreground, .white)
        XCTAssertNil(AppAccent.orange.alternateIconName)
        XCTAssertEqual(AppAccent.red.alternateIconName, "AppIconRed")
        XCTAssertEqual(AppAccent.blue.alternateIconName, "AppIconBlue")
        XCTAssertEqual(AppAccent.teal.alternateIconName, "AppIconTeal")
        XCTAssertEqual(AppAccent.green.alternateIconName, "AppIconGreen")
        XCTAssertEqual(AppAccent.purple.alternateIconName, "AppIconPurple")
        XCTAssertEqual(AppAccent.pink.alternateIconName, "AppIconPink")
    }

    func testDarkThemePreservesDefaultOrangeSurfaces() {
        let theme = CalcTheme(colorScheme: .dark, accent: .orange)

        XCTAssertEqual(theme.operatorKey, AppAccent.orange.swatch)
        XCTAssertEqual(theme.vaultAccent, AppAccent.orange.swatch)
        XCTAssertEqual(theme.displayText, .white)
        XCTAssertEqual(theme.digitKeyForeground, .white)
        XCTAssertEqual(theme.accentForeground, .black)
    }

    func testLightThemeKeepsAccentIndependentOfBackground() {
        let orange = CalcTheme(colorScheme: .light, accent: .orange)
        let blue = CalcTheme(colorScheme: .light, accent: .blue)

        XCTAssertEqual(orange.vaultBackground, blue.vaultBackground)
        XCTAssertEqual(orange.vaultCard, blue.vaultCard)
        XCTAssertEqual(orange.keypadBackground, blue.keypadBackground)
        XCTAssertNotEqual(orange.vaultAccent, blue.vaultAccent)
        XCTAssertEqual(orange.displayText, orange.primaryText)
    }

    func testStoredThemeReadsDefaults() {
        defaults.set(AppAppearance.light.rawValue, forKey: AppearancePreferenceKey.appearance)
        defaults.set(AppAccent.purple.rawValue, forKey: AppearancePreferenceKey.accent)

        let theme = CalcTheme.stored(in: defaults, system: .dark)
        XCTAssertEqual(theme.colorScheme, .light)
        XCTAssertEqual(theme.accent, .purple)
    }
}
