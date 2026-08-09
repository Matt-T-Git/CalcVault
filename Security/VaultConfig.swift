import Foundation

/// Non-secret vault configuration (no credentials).
struct VaultConfig: Codable, Sendable {
    var biometricsEnabled: Bool
    var autoLockSeconds: Int
    var photoSlideshowSeconds: Double
    var videoPlaybackRate: Float
    var isSetup: Bool
    var failedAttempts: Int
    var lockoutUntil: Date?

    init(
        biometricsEnabled: Bool,
        autoLockSeconds: Int,
        photoSlideshowSeconds: Double = 5,
        videoPlaybackRate: Float = 1,
        isSetup: Bool,
        failedAttempts: Int,
        lockoutUntil: Date?
    ) {
        self.biometricsEnabled = biometricsEnabled
        self.autoLockSeconds = autoLockSeconds
        self.photoSlideshowSeconds = photoSlideshowSeconds
        self.videoPlaybackRate = videoPlaybackRate
        self.isSetup = isSetup
        self.failedAttempts = failedAttempts
        self.lockoutUntil = lockoutUntil
    }

    static let `default` = VaultConfig(
        biometricsEnabled: false,
        autoLockSeconds: 30,
        photoSlideshowSeconds: 5,
        videoPlaybackRate: 1,
        isSetup: false,
        failedAttempts: 0,
        lockoutUntil: nil
    )

    private enum CodingKeys: String, CodingKey {
        case biometricsEnabled
        case autoLockSeconds
        case photoSlideshowSeconds
        case videoPlaybackRate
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
        isSetup = try values.decode(Bool.self, forKey: .isSetup)
        failedAttempts = try values.decode(Int.self, forKey: .failedAttempts)
        lockoutUntil = try values.decodeIfPresent(Date.self, forKey: .lockoutUntil)
    }

    static func load() -> VaultConfig {
        guard let data = try? Data(contentsOf: VaultPaths.configFile),
              let config = try? PropertyListDecoder().decode(VaultConfig.self, from: data) else {
            return .default
        }
        return config
    }

    func save() throws {
        try VaultPaths.ensureDirectories()
        let data = try PropertyListEncoder().encode(self)
        try VaultPaths.writeProtected(data, to: VaultPaths.configFile)
    }
}
