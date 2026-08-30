import SwiftUI
import Observation

@MainActor
@Observable
final class AppSession {
    enum Route: Equatable {
        case calculator
        case setup
        case vault
    }

    var route: Route = .calculator
    var isUnlocked = false
    var isSetup = false
    var biometricsEnabled = false
    var autoLockSeconds = 30
    var screenCaptureProtectionEnabled = true
    var panicModeEnabled = false
    var panicTriggers: Set<PanicTrigger> = Set(PanicTrigger.allCases)
    var panicDestination: PanicDestination = .calculator
    var statusMessage: String?
    var isBusy = false
    /// True while the app is not foreground-active, used to obscure content in snapshots.
    var isObscured = false

    private let session = VaultCryptoSession.shared
    /// Non-zero while a system UI flow we initiated (Photos picker, Face ID) is on screen.
    private var systemInteractionDepth = 0
    private var backgroundedAt: Date?

    init() {
        refreshConfig()
        Task { await VaultTemporaryFiles.shared.removeAll() }
        if !isSetup {
            Task { await orphanCleanupIfNeeded() }
        }
    }

    func refreshConfig() {
        let config = VaultConfig.load()
        isSetup = config.isSetup
        biometricsEnabled = config.biometricsEnabled
        autoLockSeconds = config.autoLockSeconds
        screenCaptureProtectionEnabled = config.screenCaptureProtectionEnabled
        panicModeEnabled = config.panicModeEnabled
        panicTriggers = config.panicTriggers
        panicDestination = config.panicDestination
    }

    func showSetup() {
        route = .setup
    }

    func dismissSetupToCalculator() {
        route = .calculator
    }

    func completeSetup(password: String, enableBiometrics: Bool) async throws {
        isBusy = true
        defer { isBusy = false }
        let outcome = try await session.setup(password: password, enableBiometrics: enableBiometrics)
        refreshConfig()
        if enableBiometrics, !outcome.biometricsEnabled {
            statusMessage = "Face ID could not be enabled: \(outcome.biometricFailure ?? "unknown error"). You can retry from Settings."
        }
        isUnlocked = true
        route = .vault
        Haptics.success()
    }

    func unlock(password: String) async throws {
        isBusy = true
        defer { isBusy = false }
        try await session.unlock(password: password)
        isUnlocked = true
        route = .vault
        Haptics.success()
    }

    func unlockWithBiometrics() async throws {
        isBusy = true
        defer { isBusy = false }
        try await session.unlockWithBiometrics()
        isUnlocked = true
        route = .vault
        Haptics.success()
    }

    @discardableResult
    func lockNow() -> Task<Void, Never> {
        NotificationCenter.default.post(name: .vaultDidLock, object: nil)
        SnapshotShield.shared.setArmed(false)

        let cleanupTask = Task {
            await session.lock()
            await VaultTemporaryFiles.shared.removeAll()
        }
        systemInteractionDepth = 0
        backgroundedAt = nil
        SecurePasteboard.clear()

        // No animation: a cross-fade from the vault to the calculator leaves frames with
        // real content on screen, and those frames can end up in the app-switcher snapshot.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isUnlocked = false
            route = .calculator
            statusMessage = nil
        }
        return cleanupTask
    }

    func activatePanicMode() {
        guard isUnlocked, route == .vault else { return }

        let destination = panicDestination
        let cleanupTask = lockNow()

        // Do not open another app until the VMK and plaintext temporary files have been cleared.
        // The calculator decoy is already visible and remains the safe fallback if opening fails.
        Task { @MainActor in
            await cleanupTask.value
            destination.openOrFallback()
        }
    }

    /// Call around system UI we present ourselves (Photos picker, biometric prompt).
    /// These push the scene to .inactive/.background without the user leaving the app.
    func beginSystemInteraction() {
        systemInteractionDepth += 1
    }

    func endSystemInteraction() {
        systemInteractionDepth = max(0, systemInteractionDepth - 1)
    }

    func handleScenePhase(_ phase: ScenePhase) {
        isObscured = phase != .active

        switch phase {
        case .inactive:
            // Transient: system sheets, Face ID prompts, Control Center, incoming calls.
            // Locking here would tear down the vault mid-flow.
            break

        case .background:
            SecurePasteboard.clear()
            Task { await VaultTemporaryFiles.shared.removeAll() }
            guard isUnlocked else { break }
            if systemInteractionDepth > 0 {
                // The Photos picker can push us to background; remember when so we can
                // enforce the auto-lock window once we come back.
                backgroundedAt = Date()
            } else {
                lockNow()
            }

        case .active:
            if let left = backgroundedAt {
                backgroundedAt = nil
                if isUnlocked, Date().timeIntervalSince(left) > Double(autoLockSeconds) {
                    lockNow()
                }
            }

        @unknown default:
            break
        }
    }

    func updateAutoLockSeconds(_ seconds: Int) throws {
        var config = VaultConfig.load()
        config.autoLockSeconds = seconds
        try config.save()
        autoLockSeconds = seconds
    }

    private func orphanCleanupIfNeeded() async {
        let config = VaultConfig.load()
        if !config.isSetup {
            try? await KeychainStore.shared.wipeAll()
        }
    }
}
