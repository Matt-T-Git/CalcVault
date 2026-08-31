import Foundation
import CryptoKit
import LocalAuthentication

/// Holds the VMK only while unlocked. Cleared on lock.
actor VaultCryptoSession {
    static let shared = VaultCryptoSession()

    let kind: VaultKind
    let paths: VaultPaths
    private var vaultMasterKey: SymmetricKey?
    private let crypto = CryptoEngine.shared
    private let keychain = KeychainStore.shared
    private let rateLimitPaths: VaultPaths

    init(
        kind: VaultKind = .primary,
        paths: VaultPaths? = nil,
        rateLimitPaths: VaultPaths? = nil
    ) {
        self.kind = kind
        self.paths = paths ?? VaultPaths(kind: kind)
        self.rateLimitPaths = rateLimitPaths ?? VaultPaths(kind: .primary)
    }

    var isUnlocked: Bool { vaultMasterKey != nil }
    var isConfigured: Bool { VaultConfig.load(from: paths).isSetup }

    func currentVMK() throws -> SymmetricKey {
        guard let vmk = vaultMasterKey else { throw SecurityError.sessionLocked }
        return vmk
    }

    func lock() {
        vaultMasterKey = nil
    }

    // MARK: - Setup

    struct SetupOutcome: Sendable {
        let biometricsEnabled: Bool
        let biometricFailure: String?
    }

    @discardableResult
    func setup(password: String, enableBiometrics: Bool) async throws -> SetupOutcome {
        var config = VaultConfig.load(from: paths)
        guard !config.isSetup else { throw SecurityError.alreadySetup }

        try paths.ensureDirectories()

        // First-launch orphan cleanup
        if kind == .primary {
            try await keychain.wipeAll()
        }

        let vmk = await crypto.generateVaultMasterKey()
        let salt = PasswordKDF.randomSalt()
        let kek = try PasswordKDF.deriveKEK(password: password, salt: salt)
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
        try checkRateLimit()

        guard FileManager.default.fileExists(atPath: paths.wrapFile.path) else {
            throw SecurityError.notSetup
        }

        let salt = try Data(contentsOf: paths.saltFile)
        let wrapped = try Data(contentsOf: paths.wrapFile)
        let kek = try PasswordKDF.deriveKEK(password: password, salt: salt)

        do {
            let vmk = try await crypto.unwrapKey(wrapped, using: kek)
            vaultMasterKey = vmk
            try clearFailedAttempts()
        } catch {
            if recordFailure {
                try recordFailedAttempt()
            }
            throw SecurityError.invalidPassword
        }
    }

    /// Records one failed PIN after both vault credentials have been tried.
    func recordFailedUnlock() throws {
        try recordFailedAttempt()
    }

    func passwordMatches(_ password: String) async throws -> Bool {
        guard FileManager.default.fileExists(atPath: paths.wrapFile.path) else {
            throw SecurityError.notSetup
        }
        let salt = try Data(contentsOf: paths.saltFile)
        let wrapped = try Data(contentsOf: paths.wrapFile)
        let kek = try PasswordKDF.deriveKEK(password: password, salt: salt)
        do {
            _ = try await crypto.unwrapKey(wrapped, using: kek)
            return true
        } catch {
            return false
        }
    }

    func unlockWithBiometrics() async throws {
        guard kind == .primary else { throw SecurityError.biometricsNotEnabled }
        try checkRateLimit()
        let config = VaultConfig.load(from: paths)
        guard config.biometricsEnabled else { throw SecurityError.biometricsNotEnabled }

        let context = LAContext()
        context.localizedReason = "Unlock calculator memory"
        context.localizedCancelTitle = "Cancel"

        do {
            let wrapped = try await keychain.loadBiometricWrappedVMK(context: context)
            // Biometric item stores the raw VMK bytes under access control
            vaultMasterKey = SymmetricKey(data: wrapped)
            try clearFailedAttempts()
        } catch let error as SecurityError {
            if case .biometricsFailed = error {
                try recordFailedAttempt()
            }
            throw error
        } catch {
            throw error
        }
    }

    // MARK: - Password / biometrics management

    func changePassword(current: String, newPassword: String) async throws {
        let vmk = try currentVMK()
        // Verify current
        let salt = try Data(contentsOf: paths.saltFile)
        let wrapped = try Data(contentsOf: paths.wrapFile)
        let kek = try PasswordKDF.deriveKEK(password: current, salt: salt)
        _ = try await crypto.unwrapKey(wrapped, using: kek)

        let newSalt = PasswordKDF.randomSalt()
        let newKEK = try PasswordKDF.deriveKEK(password: newPassword, salt: newSalt)
        let newWrapped = try await crypto.wrapKey(vmk, using: newKEK)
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

    private func checkRateLimit() throws {
        let config = VaultConfig.load(from: rateLimitPaths)
        if let until = config.lockoutUntil, until > Date() {
            let seconds = Int(until.timeIntervalSinceNow.rounded(.up))
            throw SecurityError.rateLimited(secondsRemaining: max(seconds, 1))
        }
    }

    private func recordFailedAttempt() throws {
        var config = VaultConfig.load(from: rateLimitPaths)
        config.failedAttempts += 1
        if config.failedAttempts >= 5 {
            let delay = min(pow(2.0, Double(config.failedAttempts - 4)), 300) // cap 5 min
            config.lockoutUntil = Date().addingTimeInterval(delay)
        }
        try config.save(to: rateLimitPaths)
    }

    private func clearFailedAttempts() throws {
        var config = VaultConfig.load(from: rateLimitPaths)
        config.failedAttempts = 0
        config.lockoutUntil = nil
        try config.save(to: rateLimitPaths)
    }
}
