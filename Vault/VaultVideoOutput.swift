import AVFoundation

/// How a vault player may leave the device.
///
/// `AVPlayer.allowsExternalPlayback` defaults to true, so every player has to opt in.
enum VaultVideoOutput {
    static func apply(to player: AVPlayer, airPlayEnabled: Bool) {
        player.allowsExternalPlayback = airPlayEnabled
        player.usesExternalPlaybackWhileExternalScreenIsActive = airPlayEnabled
    }

    /// An open Picture in Picture window keeps playing after the app leaves the foreground.
    /// Otherwise playback continues only when automatic Picture in Picture can start.
    static func continuesWhenObscured(
        isPictureInPictureActive: Bool,
        autoPictureInPictureEnabled: Bool,
        canStartPictureInPicture: Bool
    ) -> Bool {
        if isPictureInPictureActive { return true }
        return autoPictureInPictureEnabled && canStartPictureInPicture
    }
}
