import Foundation

/// Non-secret vault configuration (no credentials).
struct VaultConfig: Codable, Sendable {
    var biometricsEnabled: Bool
    var autoLockSeconds: Int
    var photoSlideshowSeconds: Double
    var videoPlaybackRate: Float
    /// Playback volume for vault video, `0...1`. App-level only; the system volume is untouched.
    var videoVolume: Float
    /// Seconds before a vault image is cleared from the pasteboard. `0` disables auto-clear.
    var clipboardClearSeconds: Int
    /// Hides decrypted media from screenshots and blanks Memory during recording/mirroring.
    var screenCaptureProtectionEnabled: Bool
    /// Shows a Picture in Picture button for vault video. Off leaves video inside Memory.
    var pictureInPictureEnabled: Bool
    /// Starts Picture in Picture when leaving the app. Ignored while Picture in Picture is off.
    var autoPictureInPictureEnabled: Bool
    /// Sends vault video to an AirPlay device. Off keeps playback on this device.
    var airPlayEnabled: Bool
    /// Sweeps a cover across Memory when the phone tilts sideways. Does not lock the vault.
    var tiltHideEnabled: Bool
    var tiltHideStyle: TiltHideStyle
    var panicModeEnabled: Bool
    var panicTriggers: Set<PanicTrigger>
    var panicDestination: PanicDestination
    var scientificModeEnabled: Bool
    /// When on, photos and videos taken in the app are stored without location, camera, and date details.
    var omitCaptureDetails: Bool
    /// Transition used when a photo slideshow advances. Collage is a separate playback mode.
    var photoSlideshowTransition: PhotoSlideshowTransition
    /// Stored in the primary configuration and controls whether the decoy credential is accepted.
    var decoyModeEnabled: Bool
    /// Whether encrypted backup to the user's iCloud account is switched on.
    /// The recovery key that protects it is never stored here, or anywhere.
    var iCloudBackupEnabled: Bool
    /// Set after the first post-unlock Vault tour (or Skip). Not a secret.
    var hasCompletedVaultIntro: Bool
    /// Set after the first-install Memory coach on the calculator (or Skip). Not a secret.
    var hasCompletedCalculatorCoach: Bool
    var isSetup: Bool
    var failedAttempts: Int
    var lockoutUntil: Date?

    init(
        biometricsEnabled: Bool,
        autoLockSeconds: Int,
        photoSlideshowSeconds: Double = 5,
        videoPlaybackRate: Float = 1,
        videoVolume: Float = 1,
        clipboardClearSeconds: Int = 60,
        screenCaptureProtectionEnabled: Bool = true,
        pictureInPictureEnabled: Bool = false,
        autoPictureInPictureEnabled: Bool = false,
        airPlayEnabled: Bool = false,
        tiltHideEnabled: Bool = false,
        tiltHideStyle: TiltHideStyle = .gradientBlur,
        panicModeEnabled: Bool = false,
        panicTriggers: Set<PanicTrigger> = Set(PanicTrigger.allCases),
        panicDestination: PanicDestination = .calculator,
        scientificModeEnabled: Bool = false,
        omitCaptureDetails: Bool = true,
        photoSlideshowTransition: PhotoSlideshowTransition = .cut,
        decoyModeEnabled: Bool = false,
        iCloudBackupEnabled: Bool = false,
        hasCompletedVaultIntro: Bool = false,
        hasCompletedCalculatorCoach: Bool = false,
        isSetup: Bool,
        failedAttempts: Int,
        lockoutUntil: Date?
    ) {
        self.biometricsEnabled = biometricsEnabled
        self.autoLockSeconds = autoLockSeconds
        self.photoSlideshowSeconds = photoSlideshowSeconds
        self.videoPlaybackRate = videoPlaybackRate
        self.videoVolume = videoVolume
        self.clipboardClearSeconds = clipboardClearSeconds
        self.screenCaptureProtectionEnabled = screenCaptureProtectionEnabled
        self.pictureInPictureEnabled = pictureInPictureEnabled
        self.autoPictureInPictureEnabled = pictureInPictureEnabled && autoPictureInPictureEnabled
        self.airPlayEnabled = airPlayEnabled
        self.tiltHideEnabled = tiltHideEnabled
        self.tiltHideStyle = tiltHideStyle
        self.panicModeEnabled = panicModeEnabled
        self.panicTriggers = panicTriggers
        self.panicDestination = panicDestination
        self.scientificModeEnabled = scientificModeEnabled
        self.omitCaptureDetails = omitCaptureDetails
        self.photoSlideshowTransition = photoSlideshowTransition
        self.decoyModeEnabled = decoyModeEnabled
        self.iCloudBackupEnabled = iCloudBackupEnabled
        self.hasCompletedVaultIntro = hasCompletedVaultIntro
        self.hasCompletedCalculatorCoach = hasCompletedCalculatorCoach
        self.isSetup = isSetup
        self.failedAttempts = failedAttempts
        self.lockoutUntil = lockoutUntil
    }

    static let `default` = VaultConfig(
        biometricsEnabled: false,
        autoLockSeconds: 30,
        photoSlideshowSeconds: 5,
        videoPlaybackRate: 1,
        videoVolume: 1,
        clipboardClearSeconds: 60,
        screenCaptureProtectionEnabled: true,
        pictureInPictureEnabled: false,
        autoPictureInPictureEnabled: false,
        airPlayEnabled: false,
        tiltHideEnabled: false,
        tiltHideStyle: .gradientBlur,
        panicModeEnabled: false,
        panicTriggers: Set(PanicTrigger.allCases),
        panicDestination: .calculator,
        scientificModeEnabled: false,
        omitCaptureDetails: true,
        photoSlideshowTransition: .cut,
        decoyModeEnabled: false,
        iCloudBackupEnabled: false,
        hasCompletedVaultIntro: false,
        hasCompletedCalculatorCoach: false,
        isSetup: false,
        failedAttempts: 0,
        lockoutUntil: nil
    )

    /// Preset options for the Settings picker.
    static var clipboardTTLOptions: [(label: String, seconds: Int)] {
        [
            (String(localized: "Off"), 0),
            (String(localized: "30 seconds"), 30),
            (String(localized: "1 minute"), 60),
            (String(localized: "5 minutes"), 300),
            (String(localized: "15 minutes"), 900)
        ]
    }

    private enum CodingKeys: String, CodingKey {
        case biometricsEnabled
        case autoLockSeconds
        case photoSlideshowSeconds
        case videoPlaybackRate
        case videoVolume
        case clipboardClearSeconds
        case screenCaptureProtectionEnabled
        case pictureInPictureEnabled
        case autoPictureInPictureEnabled
        case airPlayEnabled
        case tiltHideEnabled
        case tiltHideStyle
        case panicModeEnabled
        case panicTriggers
        case panicDestination
        case scientificModeEnabled
        case omitCaptureDetails
        case photoSlideshowTransition
        case decoyModeEnabled
        case iCloudBackupEnabled
        case hasCompletedVaultIntro
        case hasCompletedCalculatorCoach
        case isSetup
        case failedAttempts
        case lockoutUntil
    }

    /// Defaults newly-added preferences while preserving existing vault setup data.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        biometricsEnabled = try values.decode(Bool.self, forKey: .biometricsEnabled)
        autoLockSeconds = try values.decode(Int.self, forKey: .autoLockSeconds)
        photoSlideshowSeconds = try values.decodeIfPresent(Double.self, forKey: .photoSlideshowSeconds) ?? 5
        videoPlaybackRate = try values.decodeIfPresent(Float.self, forKey: .videoPlaybackRate) ?? 1
        videoVolume = try values.decodeIfPresent(Float.self, forKey: .videoVolume) ?? 1
        clipboardClearSeconds = try values.decodeIfPresent(Int.self, forKey: .clipboardClearSeconds) ?? 60
        screenCaptureProtectionEnabled = try values.decodeIfPresent(
            Bool.self,
            forKey: .screenCaptureProtectionEnabled
        ) ?? true
        pictureInPictureEnabled = try values.decodeIfPresent(
            Bool.self,
            forKey: .pictureInPictureEnabled
        ) ?? false
        let storedAutoPictureInPicture = try values.decodeIfPresent(
            Bool.self,
            forKey: .autoPictureInPictureEnabled
        ) ?? false
        autoPictureInPictureEnabled = pictureInPictureEnabled && storedAutoPictureInPicture
        airPlayEnabled = try values.decodeIfPresent(Bool.self, forKey: .airPlayEnabled) ?? false
        tiltHideEnabled = try values.decodeIfPresent(Bool.self, forKey: .tiltHideEnabled) ?? false
        tiltHideStyle = try values.decodeIfPresent(TiltHideStyle.self, forKey: .tiltHideStyle) ?? .gradientBlur
        panicModeEnabled = try values.decodeIfPresent(Bool.self, forKey: .panicModeEnabled) ?? false
        if let rawTriggers = try values.decodeIfPresent([String].self, forKey: .panicTriggers) {
            let decodedTriggers = Set(rawTriggers.compactMap(PanicTrigger.init(rawValue:)))
            panicTriggers = decodedTriggers.isEmpty ? Set(PanicTrigger.allCases) : decodedTriggers
        } else {
            panicTriggers = Set(PanicTrigger.allCases)
        }
        panicDestination = try values.decodeIfPresent(PanicDestination.self, forKey: .panicDestination)
            ?? .calculator
        scientificModeEnabled = try values.decodeIfPresent(Bool.self, forKey: .scientificModeEnabled) ?? false
        omitCaptureDetails = try values.decodeIfPresent(Bool.self, forKey: .omitCaptureDetails) ?? true
        photoSlideshowTransition = try values.decodeIfPresent(
            PhotoSlideshowTransition.self,
            forKey: .photoSlideshowTransition
        ) ?? .cut
        decoyModeEnabled = try values.decodeIfPresent(Bool.self, forKey: .decoyModeEnabled) ?? false
        iCloudBackupEnabled = try values.decodeIfPresent(Bool.self, forKey: .iCloudBackupEnabled) ?? false
        hasCompletedVaultIntro = try values.decodeIfPresent(Bool.self, forKey: .hasCompletedVaultIntro) ?? false
        hasCompletedCalculatorCoach = try values.decodeIfPresent(Bool.self, forKey: .hasCompletedCalculatorCoach) ?? false
        isSetup = try values.decode(Bool.self, forKey: .isSetup)
        failedAttempts = try values.decodeIfPresent(Int.self, forKey: .failedAttempts) ?? 0
        lockoutUntil = try values.decodeIfPresent(Date.self, forKey: .lockoutUntil)
    }

    static func load(from paths: VaultPaths = VaultPaths()) -> VaultConfig {
        guard let data = try? Data(contentsOf: paths.configFile),
              let config = try? PropertyListDecoder().decode(VaultConfig.self, from: data) else {
            return .default
        }
        return config
    }

    func save(to paths: VaultPaths = VaultPaths()) throws {
        try paths.ensureDirectories()
        let data = try PropertyListEncoder().encode(self)
        try VaultPaths.writeProtected(data, to: paths.configFile)
    }
}
