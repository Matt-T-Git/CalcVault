import XCTest
@testable import Calc

final class PanicModeTests: XCTestCase {
    func testDefaultPanicModeIsDisabledButAllTriggersAreAvailable() {
        XCTAssertFalse(VaultConfig.default.panicModeEnabled)
        XCTAssertEqual(PanicTrigger.allCases.count, 4)
        XCTAssertEqual(VaultConfig.default.panicTriggers, Set(PanicTrigger.allCases))
        XCTAssertEqual(VaultConfig.default.panicDestination, .calculator)
    }

    func testPanicSettingsRoundTrip() throws {
        var config = VaultConfig.default
        config.panicModeEnabled = true
        config.panicTriggers = [.flip, .flick]
        config.panicDestination = .weather

        let data = try PropertyListEncoder().encode(config)
        let decoded = try PropertyListDecoder().decode(VaultConfig.self, from: data)

        XCTAssertTrue(decoded.panicModeEnabled)
        XCTAssertEqual(decoded.panicTriggers, [.flip, .flick])
        XCTAssertEqual(decoded.panicDestination, .weather)
    }

    func testOlderConfigDefaultsNewPanicSettings() throws {
        let data = try PropertyListEncoder().encode(VaultConfig.default)
        var propertyList = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                as? [String: Any]
        )
        propertyList.removeValue(forKey: "panicModeEnabled")
        propertyList.removeValue(forKey: "panicTriggers")
        propertyList.removeValue(forKey: "panicDestination")

        let legacyData = try PropertyListSerialization.data(
            fromPropertyList: propertyList,
            format: .binary,
            options: 0
        )
        let decoded = try PropertyListDecoder().decode(VaultConfig.self, from: legacyData)

        XCTAssertFalse(decoded.panicModeEnabled)
        XCTAssertEqual(decoded.panicTriggers, Set(PanicTrigger.allCases))
        XCTAssertEqual(decoded.panicDestination, .calculator)
    }
}
