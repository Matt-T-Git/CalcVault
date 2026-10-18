import AVFoundation

/// How a vault player may leave the device.
///
/// `AVPlayer.allowsExternalPlayback` defaults to true, so every player has to opt in.
enum VaultVideoOutput {
    static func apply(to player: AVPlayer, airPlayEnabled: Bool) {
        player.allowsExternalPlayback = airPlayEnabled
        player.usesExternalPlaybackWhileExternalScreenIsActive = airPlayEnabled
    }

    /// Where the one vault video that may outlive the viewer currently sits.
    ///
    /// In-app Picture in Picture is a system window over Memory. It must not look like a lock
    /// and must not pause the player. Once the viewer is gone, the same video is held behind
    /// the calculator so the vault can lock without ending Picture in Picture.
    enum PictureInPicturePresence: Equatable {
        case inactive
        case startingInApp
        case activeInApp
        case heldOutsideViewer
    }

    /// The snapshot cover still has to win when the app is actually backgrounded.
    /// The brief inactive pulse that starts in-app Picture in Picture, and the system
    /// confirmation for deleting originals, are not that moment.
    static func shouldShowSnapshotCover(
        armed: Bool,
        applicationIsActive: Bool,
        applicationIsBackground: Bool,
        pictureInPicturePresence: PictureInPicturePresence,
        systemPromptIsActive: Bool
    ) -> Bool {
        guard armed, !applicationIsActive else { return false }
        if applicationIsBackground { return true }
        if systemPromptIsActive { return false }
        switch pictureInPicturePresence {
        case .startingInApp, .activeInApp:
            return false
        case .inactive, .heldOutsideViewer:
            return true
        }
    }

    /// The in-app lock glyph tracks scene phase. Picture in Picture's own inactive pulse
    /// is not the user leaving, so the video stays visible.
    static func shouldConcealVault(
        scenePhaseIsActive: Bool,
        pictureInPicturePresence: PictureInPicturePresence
    ) -> Bool {
        if scenePhaseIsActive { return false }
        switch pictureInPicturePresence {
        case .startingInApp, .activeInApp:
            return false
        case .inactive, .heldOutsideViewer:
            return true
        }
    }

    /// Pause only when nothing is taking the video out of the app.
    /// Automatic Picture in Picture is allowed to start on its own. Pausing here would cancel it.
    static func shouldPauseWhenObscured(
        pictureInPicturePresence: PictureInPicturePresence,
        autoPictureInPictureEnabled: Bool,
        canStartPictureInPicture: Bool
    ) -> Bool {
        if pictureInPicturePresence != .inactive { return false }
        if autoPictureInPictureEnabled && canStartPictureInPicture { return false }
        return true
    }

    /// Lock may tear the viewer down only when Picture in Picture has not claimed the player.
    static func shouldPreservePlayback(
        pictureInPicturePresence: PictureInPicturePresence
    ) -> Bool {
        pictureInPicturePresence != .inactive
    }
}
