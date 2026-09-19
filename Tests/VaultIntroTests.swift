import XCTest
@testable import Calc

final class VaultIntroTests: XCTestCase {
    func testDefaultConfigLeavesIntroIncomplete() {
        XCTAssertFalse(VaultConfig.default.hasCompletedVaultIntro)
    }

    func testOlderConfigDefaultsIntroIncomplete() throws {
        let data = try PropertyListEncoder().encode(VaultConfig.default)
        var propertyList = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                as? [String: Any]
        )
        propertyList.removeValue(forKey: "hasCompletedVaultIntro")

        let legacyData = try PropertyListSerialization.data(
            fromPropertyList: propertyList,
            format: .binary,
            options: 0
        )
        let decoded = try PropertyListDecoder().decode(VaultConfig.self, from: legacyData)
        XCTAssertFalse(decoded.hasCompletedVaultIntro)
    }

    func testIntroCompletionRoundTrips() throws {
        var config = VaultConfig.default
        config.hasCompletedVaultIntro = true

        let decoded = try PropertyListDecoder().decode(
            VaultConfig.self,
            from: PropertyListEncoder().encode(config)
        )
        XCTAssertTrue(decoded.hasCompletedVaultIntro)
    }

    func testIntroPagesCoverVaultAddAndLock() {
        XCTAssertEqual(
            VaultIntroPage.allCases.map(\.self),
            [.vault, .add, .browse, .play, .edit, .lock, .security, .appearance, .backup, .transfer]
        )
        XCTAssertEqual(VaultIntroPage.vault.title, "Your Vault")
        XCTAssertEqual(VaultIntroPage.add.title, "Add items")
        XCTAssertEqual(VaultIntroPage.browse.title, "Find items")
        XCTAssertEqual(VaultIntroPage.play.title, "Play and view")
        XCTAssertEqual(VaultIntroPage.edit.title, "Edit photos and details")
        XCTAssertEqual(VaultIntroPage.lock.title, "Lock when you are done")
        XCTAssertEqual(VaultIntroPage.security.title, "Extra security")
        XCTAssertEqual(VaultIntroPage.appearance.title, "Appearance")
        XCTAssertEqual(VaultIntroPage.backup.title, "Encrypted iCloud backup")
        XCTAssertEqual(VaultIntroPage.transfer.title, "Move to another device")
        XCTAssertTrue(VaultIntroPage.lock.message.contains("Hold AC"))
        XCTAssertTrue(VaultIntroPage.browse.message.contains("Hide from All"))
        XCTAssertTrue(VaultIntroPage.security.message.contains("Test Panic Mode"))
        XCTAssertTrue(VaultIntroPage.security.message.contains("Safari"))
        XCTAssertTrue(VaultIntroPage.appearance.message.contains("App Color"))
        XCTAssertTrue(VaultIntroPage.appearance.message.contains("App Icon"))
        XCTAssertTrue(VaultIntroPage.edit.message.contains("location"))
        XCTAssertTrue(VaultIntroPage.backup.message.contains("recovery key"))
        XCTAssertTrue(VaultIntroPage.backup.message.contains("shown once"))
        XCTAssertTrue(VaultIntroPage.backup.message.contains("**Write it down**"))
        XCTAssertTrue(VaultIntroPage.backup.message.contains("**keep it in a safe place.**"))
        XCTAssertTrue(VaultIntroPage.backup.message.contains("setup offers restore"))
        XCTAssertTrue(VaultIntroPage.transfer.message.contains("6-digit"))
    }

    func testOnboardingChromeShowsSkipAndGetStarted() {
        XCTAssertTrue(VaultIntroMode.onboarding.showsSkip)
        XCTAssertEqual(VaultIntroMode.onboarding.finishTitle, "Get started")
        XCTAssertTrue(VaultIntroMode.onboarding.finishHint.contains("Vault"))

        XCTAssertTrue(CalculatorCoachMode.onboarding.showsSkip)
        XCTAssertEqual(CalculatorCoachMode.onboarding.finishTitle, "Get started")
        XCTAssertTrue(CalculatorCoachMode.onboarding.finishHint.contains("calculator"))
    }

    func testGuideChromeHidesSkipAndUsesDone() {
        XCTAssertFalse(VaultIntroMode.guide.showsSkip)
        XCTAssertEqual(VaultIntroMode.guide.finishTitle, "Done")
        XCTAssertEqual(VaultIntroMode.guide.finishHint, "Closes the guide.")

        XCTAssertFalse(CalculatorCoachMode.guide.showsSkip)
        XCTAssertEqual(CalculatorCoachMode.guide.finishTitle, "Done")
        XCTAssertEqual(CalculatorCoachMode.guide.finishHint, "Closes the guide.")
    }

    func testCalculatorCoachPagesStayInUniverse() {
        XCTAssertEqual(CalculatorCoachPage.store.title, "Store Memory")
        XCTAssertEqual(CalculatorCoachPage.open.title, "Open Memory")
        XCTAssertTrue(CalculatorCoachPage.store.message.contains("Hold AC"))
        XCTAssertFalse(CalculatorCoachPage.store.message.localizedCaseInsensitiveContains("vault"))
        XCTAssertFalse(CalculatorCoachPage.open.message.localizedCaseInsensitiveContains("vault"))
    }

    func testIntroCompletionPersistsOnPrimaryConfig() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("Calc-Intro-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let paths = VaultPaths(kind: .primary, baseURL: root)
        var config = VaultConfig.default
        config.isSetup = true
        try config.save(to: paths)
        XCTAssertFalse(VaultConfig.load(from: paths).hasCompletedVaultIntro)

        config.hasCompletedVaultIntro = true
        try config.save(to: paths)
        XCTAssertTrue(VaultConfig.load(from: paths).hasCompletedVaultIntro)
    }
}

@MainActor
final class VaultIntroSessionTests: XCTestCase {
    func testCompleteVaultIntroIsIdempotentOnceSet() {
        let session = AppSession()
        session.hasCompletedVaultIntro = true
        session.isShowingVaultIntro = true
        session.completeVaultIntro()
        XCTAssertFalse(session.isShowingVaultIntro)
        XCTAssertTrue(session.hasCompletedVaultIntro)
    }

    func testPresentIntroSkippedWhenAlreadyCompleted() {
        let session = AppSession()
        session.hasCompletedVaultIntro = true
        session.activeVaultKind = .primary
        session.presentVaultIntroIfNeeded()
        XCTAssertFalse(session.isShowingVaultIntro)
    }

    func testPresentIntroSkippedForDecoyVault() {
        let session = AppSession()
        session.hasCompletedVaultIntro = false
        session.activeVaultKind = .decoy
        session.presentVaultIntroIfNeeded()
        XCTAssertFalse(session.isShowingVaultIntro)
    }

    func testPresentCalculatorCoachOnlyBeforeSetup() {
        let session = AppSession()
        session.hasCompletedCalculatorCoach = false
        session.isSetup = true
        session.presentCalculatorCoachIfNeeded()
        XCTAssertFalse(session.isShowingCalculatorCoach)
    }

    func testReplayShowsIntroWithoutClearingCompletion() {
        let session = AppSession()
        session.hasCompletedVaultIntro = true
        session.replayVaultIntro()
        XCTAssertTrue(session.isShowingVaultIntro)
        XCTAssertTrue(session.hasCompletedVaultIntro)
        session.completeVaultIntro()
        XCTAssertFalse(session.isShowingVaultIntro)
        XCTAssertTrue(session.hasCompletedVaultIntro)
    }
}
