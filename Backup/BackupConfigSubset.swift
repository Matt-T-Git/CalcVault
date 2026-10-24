import Foundation

/// The slice of `VaultConfig` worth carrying to a new device.
///
/// Deliberately excludes everything device-specific or security-stateful:
/// biometric enrolment cannot move, and `isSetup`, `failedAttempts` and
/// `lockoutUntil` describe this installation rather than the user's
/// preferences.
///
/// This is encrypted before upload even though it holds no keys, because
/// `decoyModeEnabled` and `panicDestination` would otherwise tell anyone
/// reading the container that a decoy vault exists.
struct BackupConfigSubset: Codable, Sendable, Equatable {
    /// Fixed identifier used to derive the encryption key, matching the
    /// pattern `VaultCryptoSession` uses for the manifest.
    static let keyID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!

    var autoLockSeconds: Int
    var photoSlideshowSeconds: Double
    var videoPlaybackRate: Float
    var videoVolume: Float
    var clipboardClearSeconds: Int
    var screenCaptureProtectionEnabled: Bool
    var pictureInPictureEnabled: Bool
    var autoPictureInPictureEnabled: Bool
    var airPlayEnabled: Bool
    var tiltHideEnabled: Bool
    var tiltHideStyle: TiltHideStyle
    var panicModeEnabled: Bool
    var panicTriggers: Set<PanicTrigger>
    var panicDestination: PanicDestination
    var scientificModeEnabled: Bool
    var omitCaptureDetails: Bool
    var photoSlideshowTransition: PhotoSlideshowTransition
    var decoyModeEnabled: Bool

    init(from config: VaultConfig) {
        autoLockSeconds = config.autoLockSeconds
        photoSlideshowSeconds = config.photoSlideshowSeconds
        videoPlaybackRate = config.videoPlaybackRate
        videoVolume = config.videoVolume
        clipboardClearSeconds = config.clipboardClearSeconds
        screenCaptureProtectionEnabled = config.screenCaptureProtectionEnabled
        pictureInPictureEnabled = config.pictureInPictureEnabled
        autoPictureInPictureEnabled = config.autoPictureInPictureEnabled
        airPlayEnabled = config.airPlayEnabled
        tiltHideEnabled = config.tiltHideEnabled
        tiltHideStyle = config.tiltHideStyle
        panicModeEnabled = config.panicModeEnabled
        panicTriggers = config.panicTriggers
        panicDestination = config.panicDestination
        scientificModeEnabled = config.scientificModeEnabled
        omitCaptureDetails = config.omitCaptureDetails
        photoSlideshowTransition = config.photoSlideshowTransition
        decoyModeEnabled = config.decoyModeEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case autoLockSeconds, photoSlideshowSeconds, videoPlaybackRate, videoVolume
        case clipboardClearSeconds, screenCaptureProtectionEnabled
        case pictureInPictureEnabled, autoPictureInPictureEnabled, airPlayEnabled
        case tiltHideEnabled, tiltHideStyle
        case panicModeEnabled, panicTriggers, panicDestination
        case scientificModeEnabled, omitCaptureDetails, photoSlideshowTransition, decoyModeEnabled
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        autoLockSeconds = try values.decode(Int.self, forKey: .autoLockSeconds)
        photoSlideshowSeconds = try values.decode(Double.self, forKey: .photoSlideshowSeconds)
        videoPlaybackRate = try values.decode(Float.self, forKey: .videoPlaybackRate)
        videoVolume = try values.decode(Float.self, forKey: .videoVolume)
        clipboardClearSeconds = try values.decode(Int.self, forKey: .clipboardClearSeconds)
        screenCaptureProtectionEnabled = try values.decode(Bool.self, forKey: .screenCaptureProtectionEnabled)
        pictureInPictureEnabled = try values.decodeIfPresent(Bool.self, forKey: .pictureInPictureEnabled) ?? false
        autoPictureInPictureEnabled = try values.decodeIfPresent(
            Bool.self,
            forKey: .autoPictureInPictureEnabled
        ) ?? false
        airPlayEnabled = try values.decodeIfPresent(Bool.self, forKey: .airPlayEnabled) ?? false
        tiltHideEnabled = try values.decodeIfPresent(Bool.self, forKey: .tiltHideEnabled) ?? false
        tiltHideStyle = try values.decodeIfPresent(TiltHideStyle.self, forKey: .tiltHideStyle) ?? .gradientBlur
        panicModeEnabled = try values.decode(Bool.self, forKey: .panicModeEnabled)
        panicTriggers = try values.decode(Set<PanicTrigger>.self, forKey: .panicTriggers)
        panicDestination = try values.decode(PanicDestination.self, forKey: .panicDestination)
        scientificModeEnabled = try values.decode(Bool.self, forKey: .scientificModeEnabled)
        omitCaptureDetails = try values.decodeIfPresent(Bool.self, forKey: .omitCaptureDetails) ?? true
        photoSlideshowTransition = try values.decodeIfPresent(
            PhotoSlideshowTransition.self,
            forKey: .photoSlideshowTransition
        ) ?? .cut
        decoyModeEnabled = try values.decode(Bool.self, forKey: .decoyModeEnabled)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(autoLockSeconds, forKey: .autoLockSeconds)
        try values.encode(photoSlideshowSeconds, forKey: .photoSlideshowSeconds)
        try values.encode(videoPlaybackRate, forKey: .videoPlaybackRate)
        try values.encode(videoVolume, forKey: .videoVolume)
        try values.encode(clipboardClearSeconds, forKey: .clipboardClearSeconds)
        try values.encode(screenCaptureProtectionEnabled, forKey: .screenCaptureProtectionEnabled)
        try values.encode(pictureInPictureEnabled, forKey: .pictureInPictureEnabled)
        try values.encode(autoPictureInPictureEnabled, forKey: .autoPictureInPictureEnabled)
        try values.encode(airPlayEnabled, forKey: .airPlayEnabled)
        try values.encode(tiltHideEnabled, forKey: .tiltHideEnabled)
        try values.encode(tiltHideStyle, forKey: .tiltHideStyle)
        try values.encode(panicModeEnabled, forKey: .panicModeEnabled)
        try values.encode(panicTriggers, forKey: .panicTriggers)
        try values.encode(panicDestination, forKey: .panicDestination)
        try values.encode(scientificModeEnabled, forKey: .scientificModeEnabled)
        try values.encode(omitCaptureDetails, forKey: .omitCaptureDetails)
        try values.encode(photoSlideshowTransition, forKey: .photoSlideshowTransition)
        try values.encode(decoyModeEnabled, forKey: .decoyModeEnabled)
    }

    /// Applies the restored preferences onto a fresh config, leaving setup and
    /// lockout state alone.
    func apply(to config: inout VaultConfig) {
        config.autoLockSeconds = autoLockSeconds
        config.photoSlideshowSeconds = photoSlideshowSeconds
        config.videoPlaybackRate = videoPlaybackRate
        config.videoVolume = videoVolume
        config.clipboardClearSeconds = clipboardClearSeconds
        config.screenCaptureProtectionEnabled = screenCaptureProtectionEnabled
        config.pictureInPictureEnabled = pictureInPictureEnabled
        config.autoPictureInPictureEnabled = pictureInPictureEnabled && autoPictureInPictureEnabled
        config.airPlayEnabled = airPlayEnabled
        config.tiltHideEnabled = tiltHideEnabled
        config.tiltHideStyle = tiltHideStyle
        config.panicModeEnabled = panicModeEnabled
        config.panicTriggers = panicTriggers
        config.panicDestination = panicDestination
        config.scientificModeEnabled = scientificModeEnabled
        config.omitCaptureDetails = omitCaptureDetails
        config.photoSlideshowTransition = photoSlideshowTransition
        config.decoyModeEnabled = decoyModeEnabled
    }
}
