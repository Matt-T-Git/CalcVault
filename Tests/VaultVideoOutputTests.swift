import AVFoundation
import XCTest
@testable import Calc

final class VaultVideoOutputTests: XCTestCase {
    func testLegacyConfigLeavesVideoOutputOff() throws {
        XCTAssertFalse(VaultConfig.default.pictureInPictureEnabled)
        XCTAssertFalse(VaultConfig.default.autoPictureInPictureEnabled)
        XCTAssertFalse(VaultConfig.default.airPlayEnabled)

        var object = try XCTUnwrap(
            try PropertyListSerialization.propertyList(
                from: PropertyListEncoder().encode(VaultConfig.default),
                options: [],
                format: nil
            ) as? [String: Any]
        )
        object.removeValue(forKey: "pictureInPictureEnabled")
        object.removeValue(forKey: "autoPictureInPictureEnabled")
        object.removeValue(forKey: "airPlayEnabled")
        let legacy = try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
        let decoded = try PropertyListDecoder().decode(VaultConfig.self, from: legacy)
        XCTAssertFalse(decoded.pictureInPictureEnabled)
        XCTAssertFalse(decoded.autoPictureInPictureEnabled)
        XCTAssertFalse(decoded.airPlayEnabled)
    }

    func testAutomaticPictureInPictureStaysOffWhenPictureInPictureIsOff() throws {
        var config = VaultConfig.default
        config.pictureInPictureEnabled = false
        config.autoPictureInPictureEnabled = true
        let decoded = try PropertyListDecoder().decode(
            VaultConfig.self,
            from: PropertyListEncoder().encode(config)
        )
        XCTAssertFalse(decoded.autoPictureInPictureEnabled)
    }

    func testBackupSubsetRoundTripsVideoOutput() throws {
        var config = VaultConfig.default
        config.pictureInPictureEnabled = true
        config.autoPictureInPictureEnabled = true
        config.airPlayEnabled = true
        let subset = BackupConfigSubset(from: config)
        let decoded = try JSONDecoder().decode(
            BackupConfigSubset.self,
            from: JSONEncoder().encode(subset)
        )
        var restored = VaultConfig.default
        decoded.apply(to: &restored)
        XCTAssertTrue(restored.pictureInPictureEnabled)
        XCTAssertTrue(restored.autoPictureInPictureEnabled)
        XCTAssertTrue(restored.airPlayEnabled)
    }

    func testLegacyBackupSubsetLeavesVideoOutputOff() throws {
        let subset = BackupConfigSubset(from: VaultConfig.default)
        var object = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(subset)) as? [String: Any]
        )
        object.removeValue(forKey: "pictureInPictureEnabled")
        object.removeValue(forKey: "autoPictureInPictureEnabled")
        object.removeValue(forKey: "airPlayEnabled")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(BackupConfigSubset.self, from: legacy)
        var restored = VaultConfig.default
        restored.pictureInPictureEnabled = true
        restored.airPlayEnabled = true
        decoded.apply(to: &restored)
        XCTAssertFalse(restored.pictureInPictureEnabled)
        XCTAssertFalse(restored.autoPictureInPictureEnabled)
        XCTAssertFalse(restored.airPlayEnabled)
    }

    func testAirPlayOffDisablesExternalPlayback() {
        let player = AVPlayer()
        XCTAssertTrue(player.allowsExternalPlayback)
        VaultVideoOutput.apply(to: player, airPlayEnabled: false)
        XCTAssertFalse(player.allowsExternalPlayback)
        XCTAssertFalse(player.usesExternalPlaybackWhileExternalScreenIsActive)
    }

    func testAirPlayOnEnablesExternalPlayback() {
        let player = AVPlayer()
        VaultVideoOutput.apply(to: player, airPlayEnabled: false)
        VaultVideoOutput.apply(to: player, airPlayEnabled: true)
        XCTAssertTrue(player.allowsExternalPlayback)
        XCTAssertTrue(player.usesExternalPlaybackWhileExternalScreenIsActive)
    }

    func testBackgroundPlaybackFollowsAutomaticPictureInPicture() {
        XCTAssertFalse(
            VaultVideoOutput.continuesWhenObscured(
                isPictureInPictureActive: false,
                autoPictureInPictureEnabled: false,
                canStartPictureInPicture: true
            )
        )
        XCTAssertTrue(
            VaultVideoOutput.continuesWhenObscured(
                isPictureInPictureActive: true,
                autoPictureInPictureEnabled: false,
                canStartPictureInPicture: false
            )
        )
        XCTAssertTrue(
            VaultVideoOutput.continuesWhenObscured(
                isPictureInPictureActive: false,
                autoPictureInPictureEnabled: true,
                canStartPictureInPicture: true
            )
        )
        XCTAssertFalse(
            VaultVideoOutput.continuesWhenObscured(
                isPictureInPictureActive: false,
                autoPictureInPictureEnabled: true,
                canStartPictureInPicture: false
            )
        )
    }
}
