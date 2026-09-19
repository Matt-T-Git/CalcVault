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
    var panicModeEnabled: Bool
    var panicTriggers: Set<PanicTrigger>
    var panicDestination: PanicDestination
    var scientificModeEnabled: Bool
    var decoyModeEnabled: Bool

    init(from config: VaultConfig) {
        autoLockSeconds = config.autoLockSeconds
        photoSlideshowSeconds = config.photoSlideshowSeconds
        videoPlaybackRate = config.videoPlaybackRate
        videoVolume = config.videoVolume
        clipboardClearSeconds = config.clipboardClearSeconds
        screenCaptureProtectionEnabled = config.screenCaptureProtectionEnabled
        panicModeEnabled = config.panicModeEnabled
        panicTriggers = config.panicTriggers
        panicDestination = config.panicDestination
        scientificModeEnabled = config.scientificModeEnabled
        decoyModeEnabled = config.decoyModeEnabled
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
        config.panicModeEnabled = panicModeEnabled
        config.panicTriggers = panicTriggers
        config.panicDestination = panicDestination
        config.scientificModeEnabled = scientificModeEnabled
        config.decoyModeEnabled = decoyModeEnabled
    }
}
