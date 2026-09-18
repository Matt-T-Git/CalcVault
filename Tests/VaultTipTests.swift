import XCTest
@testable import Calc

final class VaultTipSequenceTests: XCTestCase {
    func testHomeSequenceAdvancesWithoutTappingControls() {
        XCTAssertEqual(
            VaultHomeTipStep.add.next(
                hasLibraryItems: true,
                hasSlideshowItems: true,
                skipSettings: false
            ),
            .tabs
        )
        XCTAssertEqual(
            VaultHomeTipStep.tabs.next(
                hasLibraryItems: true,
                hasSlideshowItems: true,
                skipSettings: false
            ),
            .favourites
        )
        XCTAssertEqual(
            VaultHomeTipStep.settings.next(
                hasLibraryItems: true,
                hasSlideshowItems: true,
                skipSettings: false
            ),
            .lock
        )
    }

    func testHomeSequenceSkipsEmptyLibraryControls() {
        XCTAssertEqual(
            VaultHomeTipStep.favourites.next(
                hasLibraryItems: false,
                hasSlideshowItems: false,
                skipSettings: false
            ),
            .settings
        )
    }

    func testHomeSequenceSkipsSettingsAfterOpeningTheSheet() {
        XCTAssertEqual(
            VaultHomeTipStep.slideshow.next(
                hasLibraryItems: true,
                hasSlideshowItems: true,
                skipSettings: true
            ),
            .lock
        )
    }

    func testSettingsSequenceCoversSecurityThroughHelp() {
        XCTAssertEqual(
            VaultSettingsTipStep.allCases,
            [.security, .look, .decoy, .panic, .slideshows, .clipboard, .help, .done]
        )
        XCTAssertEqual(VaultSettingsTipStep.security.next(includeDecoy: true), .look)
        XCTAssertEqual(VaultSettingsTipStep.look.next(includeDecoy: true), .decoy)
        XCTAssertEqual(VaultSettingsTipStep.help.next(includeDecoy: true), .done)
    }

    func testSettingsSequenceSkipsDecoyInDecoyVault() {
        XCTAssertEqual(VaultSettingsTipStep.look.next(includeDecoy: false), .panic)
    }
}

@MainActor
final class VaultTipGuideTests: XCTestCase {
    func testAutoAdvanceDoesNotRequireFeatureButtons() {
        let guide = VaultTipGuide()
        guide.updateAvailability(hasLibraryItems: false, hasSlideshowItems: false, includeDecoy: true)
        XCTAssertEqual(guide.homeStep, .add)
        XCTAssertTrue(guide.showsHomeTip(.add))

        guide.completeHomeStep(.add)
        XCTAssertEqual(guide.homeStep, .tabs)
        guide.completeHomeStep(.tabs)
        XCTAssertEqual(guide.homeStep, .favourites)
        guide.completeHomeStep(.favourites)
        XCTAssertEqual(guide.homeStep, .settings)
    }

    func testOpeningSettingsHidesHomeTipsAndStartsSettingsTour() {
        let guide = VaultTipGuide()
        guide.updateAvailability(hasLibraryItems: false, hasSlideshowItems: false, includeDecoy: true)
        guide.completeHomeStep(.add)
        guide.noteSettingsOpened(includeDecoy: true)

        XCTAssertTrue(guide.hidesHomeTips)
        XCTAssertFalse(guide.showsHomeTip(.tabs))
        XCTAssertEqual(guide.settingsStep, .security)
        XCTAssertTrue(guide.showsSettingsTip(.security))

        guide.completeSettingsStep(.security)
        XCTAssertEqual(guide.settingsStep, .look)

        guide.noteSettingsClosed()
        XCTAssertFalse(guide.hidesHomeTips)
        XCTAssertTrue(guide.showsHomeTip(.tabs))
    }

    func testOpeningSettingsSkipsTheHomeSettingsTipAfterwards() {
        let guide = VaultTipGuide()
        guide.updateAvailability(hasLibraryItems: false, hasSlideshowItems: false, includeDecoy: true)
        guide.noteSettingsOpened(includeDecoy: true)
        guide.noteSettingsClosed()

        guide.completeHomeStep(.add)
        guide.completeHomeStep(.tabs)
        guide.completeHomeStep(.favourites)
        XCTAssertEqual(guide.homeStep, .lock)
    }
}
