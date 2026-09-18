import XCTest
@testable import Calc

final class PanicModeTests: XCTestCase {
    func testDefaultPanicModeIsDisabledButAllTriggersAreAvailable() {
        XCTAssertFalse(VaultConfig.default.panicModeEnabled)
        XCTAssertEqual(PanicTrigger.allCases.count, 4)
        XCTAssertEqual(VaultConfig.default.panicTriggers, Set(PanicTrigger.allCases))
        XCTAssertEqual(VaultConfig.default.panicDestination, .calculator)
        XCTAssertFalse(VaultConfig.default.scientificModeEnabled)
        XCTAssertFalse(VaultConfig.default.decoyModeEnabled)
        XCTAssertFalse(VaultConfig.default.hasCompletedVaultIntro)
        XCTAssertFalse(VaultConfig.default.hasCompletedCalculatorCoach)
    }

    @MainActor
    func testScientificOperationsAreAvailableWithoutChangingBasicMode() {
        let engine = CalculatorEngine()
        engine.inputDigit("9")
        engine.applyUnary(.squareRoot)
        XCTAssertEqual(engine.display, "3")

        engine.clear()
        engine.inputDigit("2")
        engine.setOperation(.add)
        engine.inputDigit("9")
        engine.applyUnary(.squareRoot)
        engine.equals()
        XCTAssertEqual(engine.display, "5")

        engine.clear()
        engine.inputDigit("4")
        engine.setOperation(.power)
        engine.inputDigit("2")
        engine.equals()
        XCTAssertEqual(engine.display, "16")
    }

    @MainActor
    func testBackspaceRemovesDigitsAndTrailingOperators() {
        let engine = CalculatorEngine()
        XCTAssertEqual(engine.clearButtonTitle, "AC")
        engine.inputDigit("1")
        engine.inputDigit("2")
        engine.inputDigit("3")
        XCTAssertEqual(engine.clearButtonTitle, "C")
        engine.backspace()
        XCTAssertEqual(engine.display, "12")

        engine.setOperation(.add)
        engine.backspace()
        XCTAssertEqual(engine.display, "12")

        engine.clearButtonPressed()
        XCTAssertEqual(engine.clearButtonTitle, "AC")
    }

    @MainActor
    func testExpandedScientificOperations() {
        let engine = CalculatorEngine()
        engine.inputDigit("2")
        engine.applyUnary(.cube)
        XCTAssertEqual(engine.display, "8")

        engine.clear()
        engine.inputDigit("8")
        engine.applyUnary(.cubeRoot)
        XCTAssertEqual(engine.display, "2")

        engine.clear()
        engine.inputDigit("1")
        engine.inputExponent()
        engine.inputDigit("2")
        XCTAssertEqual(engine.display, "100")

        engine.clear()
        engine.inputDigit("1")
        engine.setOperation(.modulo)
        engine.inputDigit("3")
        engine.equals()
        XCTAssertEqual(engine.display, "1")
    }

    @MainActor
    func testScientificCalculationsRetainFullPrecision() throws {
        let engine = CalculatorEngine()

        engine.inputConstant(.pi)
        engine.setOperation(.multiply)
        engine.inputConstant(.pi)
        engine.equals()
        XCTAssertEqual(try XCTUnwrap(Double(engine.display)), Double.pi * Double.pi, accuracy: 1e-15)

        engine.clear()
        engine.inputDigit("2")
        engine.applyUnary(.squareRoot)
        engine.setOperation(.multiply)
        engine.inputDigit("2")
        engine.applyUnary(.squareRoot)
        engine.equals()
        XCTAssertEqual(engine.display, "2")

        engine.clear()
        engine.inputDigit("2")
        engine.applyUnary(.squareRoot)
        engine.setOperation(.multiply)
        engine.inputDigit("2")
        engine.applyUnary(.squareRoot)
        engine.setOperation(.add)
        engine.inputDigit("1")
        engine.equals()
        XCTAssertEqual(engine.display, "3")

        engine.clear()
        engine.inputConstant(.pi)
        engine.setOperation(.multiply)
        engine.inputConstant(.pi)
        engine.setOperation(.subtract)
        engine.inputDigit("1")
        engine.equals()
        XCTAssertEqual(try XCTUnwrap(Double(engine.display)), Double.pi * Double.pi - 1, accuracy: 1e-15)

        engine.clear()
        engine.inputDigit("7")
        engine.inputDigit("5")
        engine.applyUnary(.commonLog)
        engine.setOperation(.multiply)
        engine.inputDigit("2")
        engine.equals()
        XCTAssertEqual(try XCTUnwrap(Double(engine.display)), log10(75) * 2, accuracy: 1e-15)

        engine.clear()
        engine.inputConstant(.pi)
        engine.setOperation(.divide)
        engine.inputDigit("2")
        engine.equals()
        engine.applyUnary(.sine)
        XCTAssertEqual(try XCTUnwrap(Double(engine.display)), 1, accuracy: 1e-15)
    }

    func testDecoyStorageNamespaceIsSeparateFromPrimary() {
        let primary = VaultPaths(kind: .primary)
        let decoy = VaultPaths(kind: .decoy)

        XCTAssertNotEqual(primary.root, decoy.root)
        XCTAssertNotEqual(primary.manifestFile, decoy.manifestFile)
        let itemID = UUID()
        XCTAssertNotEqual(primary.blobURL(for: itemID), decoy.blobURL(for: itemID))
    }

    func testDecoySessionUsesItsOwnKeyAndWipesOnlyItsNamespace() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("Calc-Decoy-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let paths = VaultPaths(kind: .decoy, baseURL: root)
        let rateLimitPaths = VaultPaths(kind: .primary, baseURL: root)
        let keychain = KeychainStore(service: "com.filesafe.calc.tests.\(UUID().uuidString)")
        let session = VaultCryptoSession(
            kind: .decoy,
            paths: paths,
            rateLimitPaths: rateLimitPaths,
            keychain: keychain
        )

        try await session.setup(password: "decoy-password", enableBiometrics: false)
        XCTAssertTrue(VaultConfig.load(from: paths).isSetup)
        do {
            try await session.unlock(password: "wrong-password", recordFailure: false)
            XCTFail("A wrong decoy password must be rejected.")
        } catch {
            // Expected.
        }
        try await session.unlock(password: "decoy-password")
        let isUnlocked = await session.isUnlocked
        XCTAssertTrue(isUnlocked)

        try await session.wipeVault()
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.wrapFile.path))
        XCTAssertFalse(VaultConfig.load(from: paths).isSetup)
        try await keychain.deleteLockoutState()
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
        XCTAssertFalse(decoded.scientificModeEnabled)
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
        XCTAssertFalse(decoded.decoyModeEnabled)
    }
}
