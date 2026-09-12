import XCTest

final class AccessibilitySmokeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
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
        XCTAssertEqual(app.buttons["calculator.backspace"].label, "Backspace")
        XCTAssertTrue(app.buttons["calculator.memory"].label.contains("AC"))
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
    }

    func testCalculatorControlsRemainReachableInLightAppearance() {
        XCTAssertTrue(app.buttons["calculator.digit.0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["calculator.memory"].exists)
        XCTAssertTrue(app.buttons["calculator.operator.+"].exists)
        XCTAssertTrue(app.buttons["calculator.backspace"].exists)
    }
}
