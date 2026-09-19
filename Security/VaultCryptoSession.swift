import Foundation
import CryptoKit
import LocalAuthentication

/// Holds the VMK only while unlocked. Cleared on lock.
actor VaultCryptoSession {
    static let shared = VaultCryptoSession()

    let kind: VaultKind
    let paths: VaultPaths
    private var vaultMasterKey: SymmetricKey?
    private var lockGeneration = 0
    private let crypto = CryptoEngine.shared
    private let keychain: KeychainStore
    private let rateLimitPaths: VaultPaths

    init(
        kind: VaultKind = .primary,
        paths: VaultPaths? = nil,
        rateLimitPaths: VaultPaths? = nil,
        keychain: KeychainStore = .shared
    ) {
        self.kind = kind
        self.paths = paths ?? VaultPaths(kind: kind)
        self.rateLimitPaths = rateLimitPaths ?? VaultPaths(kind: .primary)
        self.keychain = keychain
    }

    var isUnlocked: Bool { vaultMasterKey != nil }
    var isConfigured: Bool { VaultConfig.load(from: paths).isSetup }

    func currentVMK() throws -> SymmetricKey {
        guard let vmk = vaultMasterKey else { throw SecurityError.sessionLocked }
        return vmk
    }

    func lock() {
        lockGeneration &+= 1
        vaultMasterKey = nil
    }

    // MARK: - Setup

    struct SetupOutcome: Sendable {
        let biometricsEnabled: Bool
        let biometricFailure: String?
    }

    @discardableResult
    func setup(password: String, enableBiometrics: Bool) async throws -> SetupOutcome {
        try validatePassword(password)
        var config = VaultConfig.load(from: paths)
        guard !config.isSetup else { throw SecurityError.alreadySetup }

        try paths.ensureDirectories()

        // First-launch orphan cleanup
        if kind == .primary {
            try await keychain.wipeAll()
        }

        let vmk = await crypto.generateVaultMasterKey()
        let salt = PasswordKDF.randomSalt()
        let kek = try await PasswordKDF.deriveKEK(password: password, salt: salt)
        let wrapped = try await crypto.wrapKey(vmk, using: kek)

        try VaultPaths.writeProtected(salt, to: paths.saltFile)
        try VaultPaths.writeProtected(wrapped, to: paths.wrapFile)

        // Biometric enrollment is a convenience layer on top of the password.
        // If the keychain refuses it, setup still succeeds password-only.
        var biometricFailure: String?
        if enableBiometrics {
            do {
                try await storeBiometricVMK(vmk)
                config.biometricsEnabled = true
            } catch {
                biometricFailure = (error as? SecurityError)?.errorDescription ?? error.localizedDescription
            }
        }

        try await clearFailedAttempts()
        config.failedAttempts = 0
        config.lockoutUntil = nil

        // Empty encrypted manifest
        let empty = VaultManifest()
        try await persistManifest(empty, vmk: vmk)

        // Commit setup only after the manifest exists, so a failed first setup can be retried.
        config.isSetup = true
        try config.save(to: paths)
        vaultMasterKey = vmk

        return SetupOutcome(
            biometricsEnabled: config.biometricsEnabled,
            biometricFailure: biometricFailure
        )
    }

    // MARK: - Unlock

    func unlock(password: String, recordFailure: Bool = true) async throws {
        let expectedGeneration = lockGeneration
        try await checkRateLimit()

        guard FileManager.default.fileExists(atPath: paths.wrapFile.path) else {
            throw SecurityError.notSetup
        }

        let salt = try Data(contentsOf: paths.saltFile)
        let wrapped = try Data(contentsOf: paths.wrapFile)
        let kek = try await PasswordKDF.deriveKEK(password: password, salt: salt)

        let vmk: SymmetricKey
        do {
            vmk = try await crypto.unwrapKey(wrapped, using: kek)
        } catch {
            if recordFailure {
                try await recordFailedAttempt()
            }
            throw SecurityError.invalidPassword
        }
        try await clearFailedAttempts()
        guard lockGeneration == expectedGeneration else {
            throw SecurityError.sessionLocked
        }
        vaultMasterKey = vmk
    }

    /// Records one failed PIN after both vault credentials have been tried.
    func recordFailedUnlock() async throws {
        try await recordFailedAttempt()
    }

    /// Derives the vault master key from a code without unlocking the session.
    ///
    /// Used when enabling iCloud backup for the decoy vault: its key has to be
    /// re-sealed under the recovery key, but the decoy must not be left
    /// unlocked as a side effect.
    func vaultMasterKey(forPassword password: String) async throws -> SymmetricKey {
        guard FileManager.default.fileExists(atPath: paths.wrapFile.path) else {
            throw SecurityError.notSetup
        }
        let salt = try Data(contentsOf: paths.saltFile)
        let wrapped = try Data(contentsOf: paths.wrapFile)
        let kek = try await PasswordKDF.deriveKEK(password: password, salt: salt)
        return try await crypto.unwrapKey(wrapped, using: kek)
    }

    /// Installs a master key recovered from a cloud backup and seals it under
    /// a freshly chosen code.
    ///
    /// The old `wrap.dat` is never uploaded, so restore always writes new key
    /// material rather than reusing the previous device's.
    func adoptRestoredVaultMasterKey(
        _ vmk: SymmetricKey,
        newPassword: String
    ) async throws {
        try validatePassword(newPassword)
        try paths.ensureDirectories()

        let salt = PasswordKDF.randomSalt()
        let kek = try await PasswordKDF.deriveKEK(password: newPassword, salt: salt)
        let wrapped = try await crypto.wrapKey(vmk, using: kek)

        try VaultPaths.writeProtected(salt, to: paths.saltFile)
        try VaultPaths.writeProtected(wrapped, to: paths.wrapFile)

        var config = VaultConfig.load(from: paths)
        config.isSetup = true
        config.biometricsEnabled = false
        config.failedAttempts = 0
        config.lockoutUntil = nil
        try config.save(to: paths)

        vaultMasterKey = vmk
    }

    func passwordMatches(_ password: String) async throws -> Bool {
        guard FileManager.default.fileExists(atPath: paths.wrapFile.path) else {
            throw SecurityError.notSetup
        }
        let salt = try Data(contentsOf: paths.saltFile)
        let wrapped = try Data(contentsOf: paths.wrapFile)
        let kek = try await PasswordKDF.deriveKEK(password: password, salt: salt)
        do {
            _ = try await crypto.unwrapKey(wrapped, using: kek)
            return true
        } catch {
            return false
        }
    }

    func unlockWithBiometrics() async throws {
        guard kind == .primary else { throw SecurityError.biometricsNotEnabled }
        let expectedGeneration = lockGeneration
        try await checkRateLimit()
        let config = VaultConfig.load(from: paths)
        guard config.biometricsEnabled else { throw SecurityError.biometricsNotEnabled }

        let context = LAContext()
        context.localizedReason = String(localized: "Unlock calculator memory")
        context.localizedCancelTitle = String(localized: "Cancel")

        do {
            let wrapped = try await keychain.loadBiometricWrappedVMK(context: context)
            // Biometric item stores the raw VMK bytes under access control
            try await clearFailedAttempts()
            guard lockGeneration == expectedGeneration else {
                throw SecurityError.sessionLocked
            }
            vaultMasterKey = SymmetricKey(data: wrapped)
        } catch let error as SecurityError {
            if case .biometricsFailed = error {
                try await recordFailedAttempt()
            }
            throw error
        } catch {
            throw error
        }
    }

    // MARK: - Password / biometrics management

    func changePassword(current: String, newPassword: String) async throws {
        try validatePassword(newPassword)
        let expectedGeneration = lockGeneration
        let vmk = try currentVMK()
        // Verify current
        let salt = try Data(contentsOf: paths.saltFile)
        let wrapped = try Data(contentsOf: paths.wrapFile)
        let kek = try await PasswordKDF.deriveKEK(password: current, salt: salt)
        _ = try await crypto.unwrapKey(wrapped, using: kek)

        let newSalt = PasswordKDF.randomSalt()
        let newKEK = try await PasswordKDF.deriveKEK(password: newPassword, salt: newSalt)
        let newWrapped = try await crypto.wrapKey(vmk, using: newKEK)
        guard lockGeneration == expectedGeneration, vaultMasterKey != nil else {
            throw SecurityError.sessionLocked
        }
        try VaultPaths.writeProtected(newSalt, to: paths.saltFile)
        try VaultPaths.writeProtected(newWrapped, to: paths.wrapFile)
    }

    func setBiometricsEnabled(_ enabled: Bool) async throws {
        guard kind == .primary else { throw SecurityError.biometricsNotEnabled }
        let vmk = try currentVMK()
        var config = VaultConfig.load(from: paths)
        if enabled {
            try await storeBiometricVMK(vmk)
            config.biometricsEnabled = true
        } else {
            try await keychain.deleteBiometricWrappedVMK()
            config.biometricsEnabled = false
        }
        try config.save(to: paths)
    }

    func wipeVault() async throws {
        lock()
        if kind == .primary {
            try await keychain.wipeAll()
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: paths.root.path) {
            try fm.removeItem(at: paths.root)
        }
        let config = VaultConfig.default
        try paths.ensureDirectories()
        try config.save(to: paths)
    }

    // MARK: - Manifest / file helpers used by VaultStore

    func persistManifest(_ manifest: VaultManifest, vmk: SymmetricKey? = nil) async throws {
        try Task.checkCancellation()
        let key = try vmk ?? currentVMK()
        let data = try JSONEncoder().encode(manifest)
        let encrypted = try await crypto.encrypt(data, using: fileKey(for: ManifestID.id, vmk: key))
        // Encryption may suspend after the vault has locked and its owning task was cancelled.
        // Never commit that stale manifest after control returns.
        try Task.checkCancellation()
        try VaultPaths.writeProtected(encrypted, to: paths.manifestFile)
    }

    func loadManifest() async throws -> VaultManifest {
        let vmk = try currentVMK()
        guard FileManager.default.fileExists(atPath: paths.manifestFile.path) else {
            return VaultManifest()
        }
        let encrypted = try Data(contentsOf: paths.manifestFile)
        let data = try await crypto.decrypt(encrypted, using: fileKey(for: ManifestID.id, vmk: vmk))
        return try JSONDecoder().decode(VaultManifest.self, from: data)
    }

    func encryptPayload(_ data: Data, fileID: UUID) async throws -> Data {
        let vmk = try currentVMK()
        return try await crypto.encrypt(data, using: fileKey(for: fileID, vmk: vmk))
    }

    func decryptPayload(_ data: Data, fileID: UUID) async throws -> Data {
        let vmk = try currentVMK()
        return try await crypto.decrypt(data, using: fileKey(for: fileID, vmk: vmk))
    }

    func encryptFile(
        from source: URL,
        fileID: UUID,
        large: Bool,
        destinationURL: URL? = nil
    ) async throws {
        let vmk = try currentVMK()
        let key = fileKey(for: fileID, vmk: vmk)
        let dest = destinationURL ?? paths.blobURL(for: fileID)
        if large {
            try await crypto.encryptLargeFile(at: source, to: dest, using: key)
        } else {
            try await crypto.encryptFile(at: source, to: dest, using: key)
        }
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: dest.path
        )
    }

    func decryptFile(fileID: UUID, large: Bool) async throws -> Data {
        let vmk = try currentVMK()
        let key = fileKey(for: fileID, vmk: vmk)
        let url = paths.blobURL(for: fileID)
        if large {
            return try await crypto.decryptLargeFile(at: url, using: key)
        } else {
            return try await crypto.decryptFile(at: url, using: key)
        }
    }

    func decryptFile(fileID: UUID, large: Bool, to destinationURL: URL) async throws {
        let vmk = try currentVMK()
        let key = fileKey(for: fileID, vmk: vmk)
        let sourceURL = paths.blobURL(for: fileID)
        if large {
            try await crypto.decryptLargeFile(at: sourceURL, to: destinationURL, using: key)
        } else {
            try await crypto.decryptFile(at: sourceURL, to: destinationURL, using: key)
        }
    }

    // MARK: - Private

    private enum ManifestID {
        static let id = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    }

    private func fileKey(for id: UUID, vmk: SymmetricKey) -> SymmetricKey {
        // Sync call into actor method via assuming crypto is reentrant-safe for pure HKDF
        // CryptoEngine.fileKey is sync nonisolated-equivalent; call through await on shared
        // We duplicate HKDF here to avoid actor hop for pure function:
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: vmk,
            salt: Data("Calc.FEK.v1".utf8),
            info: Data(id.uuidString.utf8),
            outputByteCount: 32
        )
    }

    private func storeBiometricVMK(_ vmk: SymmetricKey) async throws {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            throw SecurityError.biometricsUnavailable
        }
        let raw = vmk.withUnsafeBytes { Data($0) }
        try await keychain.saveBiometricWrappedVMK(raw)
    }

    private func checkRateLimit() async throws {
        let state = try await migratedLockoutState()
        if let until = state.lockoutUntil, until > Date() {
            let seconds = Int(until.timeIntervalSinceNow.rounded(.up))
            throw SecurityError.rateLimited(secondsRemaining: max(seconds, 1))
        }
    }

    private func migratedLockoutState() async throws -> LockoutState {
        if let state = try await keychain.loadLockoutState() {
            try scrubLegacyLockoutConfig()
            return state
        }

        let config = VaultConfig.load(from: rateLimitPaths)
        let migrated = LockoutState(
            failedAttempts: config.failedAttempts,
            lockoutUntil: config.lockoutUntil
        )
        try await keychain.saveLockoutState(migrated)
        try scrubLegacyLockoutConfig(config)
        return migrated
    }

    private func recordFailedAttempt() async throws {
        _ = try await migratedLockoutState()
        try await keychain.recordFailedUnlock()
    }

    private func clearFailedAttempts() async throws {
        try await keychain.clearLockoutState()
    }

    private func scrubLegacyLockoutConfig(_ loadedConfig: VaultConfig? = nil) throws {
        var config = loadedConfig ?? VaultConfig.load(from: rateLimitPaths)
        guard config.failedAttempts != 0 || config.lockoutUntil != nil else { return }
        config.failedAttempts = 0
        config.lockoutUntil = nil
        try config.save(to: rateLimitPaths)
    }

    private func validatePassword(_ password: String) throws {
        guard password.count >= 8 else {
            throw SecurityError.passwordTooShort
        }
    }
}
