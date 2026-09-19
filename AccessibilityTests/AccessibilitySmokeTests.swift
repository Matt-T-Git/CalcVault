import XCTest

// XCUIApplication and the element queries it vends are main-actor isolated,
// and UI tests already run on the main thread. Declaring that here is what
// lets the test bodies touch them without crossing an isolation boundary.
@MainActor
final class AccessibilitySmokeTests: XCTestCase {
    private var app: XCUIApplication!

    // The async overload inherits the class's isolation; a synchronous
    // override would stay nonisolated because the superclass declares it so.
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = launchArguments
        app.launch()
    }

    private var launchArguments: [String] {
        var arguments = [
            "--accessibility-smoke",
            "-appearance.mode",
            name.contains("LightAppearance") ? "light" : "dark",
            "-appearance.accent",
            "orange"
        ]
        if name.contains("LargeText") {
            arguments += [
                "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityXXXL"
            ]
        } else if name.contains("RTL") {
            arguments += [
                "-AppleLanguages",
                "(ar)",
                "-AppleLocale",
                "ar_SA"
            ]
        }
        return arguments
    }

    func testCalculatorHasDiscoverablePrimaryControls() {
        XCTAssertTrue(app.buttons["0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["calculator.memory"].exists)
        XCTAssertTrue(app.buttons["calculator.digit.7"].exists)
        XCTAssertTrue(app.buttons["calculator.operator.+"].exists)
        XCTAssertTrue(app.buttons["calculator.function.%"].exists)
        XCTAssertTrue(app.buttons["calculator.backspace"].exists)
        XCTAssertEqual(app.buttons["calculator.operator.+"].label, "+")
        XCTAssertTrue(app.buttons["calculator.backspace"].isHittable)
    }

    func testHoldingCOpensMemorySetup() {
        let memoryKey = app.buttons["calculator.memory"]
        XCTAssertTrue(memoryKey.waitForExistence(timeout: 5))

        memoryKey.press(forDuration: 1.1)

        XCTAssertTrue(app.secureTextFields.element(boundBy: 0).waitForExistence(timeout: 5))
    }

    func testCalculatorControlsRemainReachableWithLargeText() {
        XCTAssertTrue(app.buttons["calculator.digit.0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["calculator.memory"].exists)
        XCTAssertTrue(app.buttons["calculator.function.%"].exists)
    }

    func testCalculatorControlsRemainReachableInRTL() {
        XCTAssertTrue(app.buttons["calculator.digit.0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["calculator.operator.+"].exists)
        XCTAssertTrue(app.buttons["calculator.digit.7"].exists)
        XCTAssertTrue(app.buttons["calculator.digit.9"].exists)
        let seven = app.buttons["calculator.digit.7"].frame
        let nine = app.buttons["calculator.digit.9"].frame
        XCTAssertLessThan(seven.minX, nine.minX, "Digit order stays 7 then 9 even in Arabic")
    }

    func testCalculatorControlsRemainReachableInLightAppearance() {
        XCTAssertTrue(app.buttons["calculator.digit.0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["calculator.memory"].exists)
        XCTAssertTrue(app.buttons["calculator.operator.+"].exists)
        XCTAssertTrue(app.buttons["calculator.backspace"].exists)
    }

    func testCalculatorDoesNotShowVaultIntroOrTips() {
        XCTAssertTrue(app.buttons["calculator.memory"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.otherElements["vault.intro"].exists)
        XCTAssertFalse(app.otherElements["calculator.coach"].exists)
        XCTAssertFalse(app.buttons["vault.intro.skip"].exists)
        XCTAssertFalse(app.buttons["vault.intro.continue"].exists)
        XCTAssertFalse(app.buttons["vault.import"].exists)
        XCTAssertFalse(app.buttons["vault.lock"].exists)
    }
}
