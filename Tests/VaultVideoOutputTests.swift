import AVFoundation
import Photos
import XCTest
@testable import Calc

final class VaultVideoOutputTests: XCTestCase {
    func testCaptureAndSlideshowPreferencesDefaultAndSurviveLegacyConfig() throws {
        XCTAssertTrue(VaultConfig.default.omitCaptureDetails)
        XCTAssertEqual(VaultConfig.default.photoSlideshowTransition, .cut)

        var object = try XCTUnwrap(
            try PropertyListSerialization.propertyList(
                from: PropertyListEncoder().encode(VaultConfig.default),
                options: [],
                format: nil
            ) as? [String: Any]
        )
        object.removeValue(forKey: "omitCaptureDetails")
        object.removeValue(forKey: "photoSlideshowTransition")
        let legacy = try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
        let decoded = try PropertyListDecoder().decode(VaultConfig.self, from: legacy)
        XCTAssertTrue(decoded.omitCaptureDetails)
        XCTAssertEqual(decoded.photoSlideshowTransition, .cut)
    }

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
        XCTAssertTrue(
            VaultVideoOutput.shouldPauseWhenObscured(
                pictureInPicturePresence: .inactive,
                autoPictureInPictureEnabled: false,
                canStartPictureInPicture: true
            )
        )
        XCTAssertFalse(
            VaultVideoOutput.shouldPauseWhenObscured(
                pictureInPicturePresence: .activeInApp,
                autoPictureInPictureEnabled: false,
                canStartPictureInPicture: false
            )
        )
        XCTAssertFalse(
            VaultVideoOutput.shouldPauseWhenObscured(
                pictureInPicturePresence: .inactive,
                autoPictureInPictureEnabled: true,
                canStartPictureInPicture: true
            )
        )
        XCTAssertTrue(
            VaultVideoOutput.shouldPauseWhenObscured(
                pictureInPicturePresence: .inactive,
                autoPictureInPictureEnabled: true,
                canStartPictureInPicture: false
            )
        )
    }

    func testInAppStartPulseDoesNotLookLikeALock() {
        XCTAssertFalse(
            VaultVideoOutput.shouldConcealVault(
                scenePhaseIsActive: false,
                pictureInPicturePresence: .startingInApp
            )
        )
        XCTAssertFalse(
            VaultVideoOutput.shouldShowSnapshotCover(
                armed: true,
                applicationIsActive: false,
                applicationIsBackground: false,
                pictureInPicturePresence: .startingInApp,
                systemPromptIsActive: false
            )
        )
    }

    func testActivePictureInPictureDoesNotCoverTheReturnTransition() {
        XCTAssertFalse(
            VaultVideoOutput.shouldConcealVault(
                scenePhaseIsActive: false,
                pictureInPicturePresence: .activeInApp
            )
        )
        XCTAssertFalse(
            VaultVideoOutput.shouldShowSnapshotCover(
                armed: true,
                applicationIsActive: false,
                applicationIsBackground: false,
                pictureInPicturePresence: .activeInApp,
                systemPromptIsActive: false
            )
        )
        XCTAssertFalse(
            VaultVideoOutput.shouldShowSnapshotCover(
                armed: true,
                applicationIsActive: true,
                applicationIsBackground: false,
                pictureInPicturePresence: .activeInApp,
                systemPromptIsActive: false
            )
        )
    }

    func testLeavingTheAppStillCoversTheVaultDuringPictureInPicture() {
        XCTAssertTrue(
            VaultVideoOutput.shouldShowSnapshotCover(
                armed: true,
                applicationIsActive: false,
                applicationIsBackground: true,
                pictureInPicturePresence: .activeInApp,
                systemPromptIsActive: false
            )
        )
        XCTAssertTrue(
            VaultVideoOutput.shouldShowSnapshotCover(
                armed: true,
                applicationIsActive: false,
                applicationIsBackground: true,
                pictureInPicturePresence: .heldOutsideViewer,
                systemPromptIsActive: false
            )
        )
        XCTAssertTrue(
            VaultVideoOutput.shouldPreservePlayback(pictureInPicturePresence: .startingInApp)
        )
        XCTAssertTrue(
            VaultVideoOutput.shouldPreservePlayback(pictureInPicturePresence: .activeInApp)
        )
        XCTAssertFalse(
            VaultVideoOutput.shouldPreservePlayback(pictureInPicturePresence: .inactive)
        )
    }

    func testPhotoDeletionPromptDoesNotCoverItself() {
        XCTAssertFalse(
            VaultVideoOutput.shouldShowSnapshotCover(
                armed: true,
                applicationIsActive: false,
                applicationIsBackground: false,
                pictureInPicturePresence: .inactive,
                systemPromptIsActive: true
            )
        )
        XCTAssertTrue(
            VaultVideoOutput.shouldShowSnapshotCover(
                armed: true,
                applicationIsActive: false,
                applicationIsBackground: true,
                pictureInPicturePresence: .inactive,
                systemPromptIsActive: true
            )
        )
    }

    func testDeletingOriginalsRequiresFullPhotoAccess() {
        XCTAssertTrue(PhotoLibraryDeleter.canDeleteOriginals(.authorized))
        XCTAssertFalse(PhotoLibraryDeleter.canDeleteOriginals(.limited))
        XCTAssertFalse(PhotoLibraryDeleter.canDeleteOriginals(.denied))
        XCTAssertFalse(PhotoLibraryDeleter.canDeleteOriginals(.restricted))
        XCTAssertFalse(PhotoLibraryDeleter.canDeleteOriginals(.notDetermined))
    }

    func testLockWipeKeepsThePictureInPictureFile() async throws {
        let kept = try await VaultTemporaryFiles.shared.makeURL(filename: "keep.mov")
        try Data("keep".utf8).write(to: kept)
        let dropped = try await VaultTemporaryFiles.shared.makeURL(filename: "drop.mov")
        try Data("drop".utf8).write(to: dropped)

        await VaultTemporaryFiles.shared.removeAll(keeping: [kept])

        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dropped.path))
        await VaultTemporaryFiles.shared.removeAll()
    }
}
