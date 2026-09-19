import XCTest
@testable import Calc

@MainActor
final class LocalizationTests: XCTestCase {
    func testCommonChromeLooksUpStrings() {
        XCTAssertEqual(String(localized: "Cancel"), "Cancel")
        XCTAssertEqual(String(localized: "Settings"), "Settings")
        XCTAssertEqual(String(localized: "Memory"), "Memory")
        XCTAssertEqual(String(localized: "Vault"), "Vault")
        XCTAssertEqual(String(localized: "Audio"), "Audio")
        XCTAssertEqual(String(localized: "No audio is available."), "No audio is available.")
        XCTAssertEqual(String(localized: "Skip"), "Skip")
        XCTAssertEqual(String(localized: "Get started"), "Get started")
        XCTAssertEqual(String(localized: "Your Vault"), "Your Vault")
        XCTAssertEqual(String(localized: "Vault tour"), "Vault tour")
        XCTAssertEqual(String(localized: "Open Settings"), "Open Settings")
        XCTAssertEqual(String(localized: "Replay the tour"), "Replay the tour")
    }

    func testSecurityErrorsUseLocalizedCopy() {
        XCTAssertEqual(SecurityError.invalidPassword.localizedDescription, "Incorrect password.")
        XCTAssertTrue(SecurityError.photoLibraryAccessDenied.localizedDescription.contains("Open Settings"))
        XCTAssertTrue(SecurityError.cameraAccessDenied.localizedDescription.contains("Open Settings"))
        XCTAssertTrue(SecurityError.fileUnreadable.localizedDescription.contains("Unlock"))
        XCTAssertTrue(
            SecurityError.rateLimited(secondsRemaining: 1).localizedDescription.contains("1")
        )
        XCTAssertTrue(SecurityError.iCloudAccountUnavailable.localizedDescription.contains("iCloud Drive"))
        XCTAssertTrue(SecurityError.iCloudRestricted.localizedDescription.contains("restricted"))
        XCTAssertTrue(SecurityError.iCloudTemporarilyUnavailable.localizedDescription.contains("temporarily"))
        XCTAssertTrue(SecurityError.iCloudUnreachable.localizedDescription.contains("connection"))
        let storage = SecurityError.insufficientStorage(neededBytes: 12_400_000_000).localizedDescription
        XCTAssertTrue(storage.contains("Free at least"), storage)
        XCTAssertTrue(storage.contains("iPhone") || storage.contains("iPad"), storage)
    }

    func testEnumTitlesAreLocalized() {
        XCTAssertEqual(AppAppearance.dark.title, "Dark")
        XCTAssertEqual(AppAccent.red.title, "Red")
        XCTAssertEqual(PanicTrigger.shake.title, "Shake")
        XCTAssertEqual(PanicDestination.calculator.title, "Calculator decoy")
    }

    func testPluralNoticesFormatCount() {
        let one = String(localized: "Deleted \(1) items from Memory.")
        let many = String(localized: "Deleted \(4) items from Memory.")
        XCTAssertTrue(one.contains("1"))
        XCTAssertTrue(many.contains("4"))
        XCTAssertNotEqual(one, many)
    }

    func testSpanishBundleTranslatesCancel() throws {
        guard let path = Bundle(for: AppearancePreferences.self).path(forResource: "es", ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            throw XCTSkip("Spanish localization not copied into the test host")
        }
        XCTAssertEqual(bundle.localizedString(forKey: "Cancel", value: "MISSING", table: nil), "Cancelar")
    }

    func testNewLocalesTranslateCancel() throws {
        let expected = [
            "it": "Annulla",
            "pt-PT": "Cancelar",
            "sv": "Avbryt",
            "pl": "Anuluj",
            "uk": "Скасувати",
        ]
        for (locale, cancel) in expected {
            guard let path = Bundle(for: AppearancePreferences.self).path(forResource: locale, ofType: "lproj"),
                  let bundle = Bundle(path: path) else {
                throw XCTSkip("\(locale) localization not copied into the test host")
            }
            XCTAssertEqual(
                bundle.localizedString(forKey: "Cancel", value: "MISSING", table: nil),
                cancel,
                locale
            )
        }
    }
}
