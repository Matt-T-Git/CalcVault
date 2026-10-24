import SwiftUI
import Observation
import CryptoKit
import LocalAuthentication
import UIKit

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
    var activeVaultKind: VaultKind = .primary
    var biometricsEnabled = false
    var autoLockSeconds = 30
    var screenCaptureProtectionEnabled = true
    var pictureInPictureEnabled = false
    var autoPictureInPictureEnabled = false
    var airPlayEnabled = false
    var biometryType: LABiometryType = .none
    var biometricUnavailableReason: String?
    var photoSlideshowSeconds: Double = 5
    var videoPlaybackRate: Float = 1
    var clipboardClearSeconds: Int = 60
    var tiltHideEnabled = false
    var tiltHideStyle: TiltHideStyle = .gradientBlur
    /// Manual cover while Tilt to Hide is on. Sensor tilt resumes after the phone is upright.
    var tiltHideCommand: TiltHideCommand = .follow
    var panicModeEnabled = false
    var panicTriggers: Set<PanicTrigger> = Set(PanicTrigger.allCases)
    var panicDestination: PanicDestination = .calculator
    var scientificModeEnabled = false
    var omitCaptureDetails = true
    var photoSlideshowTransition: PhotoSlideshowTransition = .cut
    var decoyModeEnabled = false
    var decoyConfigured = false
    var iCloudBackupEnabled = false
    let backupStatus = CloudBackupStatus()
    var hasCompletedVaultIntro = false
    var isShowingVaultIntro = false
    var hasCompletedCalculatorCoach = false
    var isShowingCalculatorCoach = false
    var hasOpenedMemoryEntry = false
    var statusMessage: String?
    var isBusy = false
    /// True while the app is not foreground-active, used to obscure content in snapshots.
    var isObscured = false
    /// Picture in Picture's open and close both look like leaving. Don't cover or lock for that.
    private var suppressPictureInPictureLock = false

    private let primarySession = VaultCryptoSession(kind: .primary)
    private let decoySession = VaultCryptoSession(kind: .decoy)
    private let primaryStore: VaultStore
    private let decoyStore: VaultStore
    /// Non-zero while a system UI flow we initiated (Photos picker, Face ID) is on screen.
    private var systemInteractionDepth = 0
    private var backgroundedAt: Date?
    private var pendingSetupPassword: String?
    private var isLocking = false

    var activeStore: VaultStore {
        activeVaultKind == .primary ? primaryStore : decoyStore
    }

    var activePaths: VaultPaths {
        VaultPaths(kind: activeVaultKind)
    }

    private var activeSession: VaultCryptoSession {
        activeVaultKind == .primary ? primarySession : decoySession
    }

    init() {
        primaryStore = VaultStore(
            session: primarySession,
            paths: VaultPaths(kind: .primary)
        )
        decoyStore = VaultStore(
            session: decoySession,
            paths: VaultPaths(kind: .decoy)
        )
        refreshConfig()
        Task { await VaultTemporaryFiles.shared.removeAll() }
        if !isSetup {
            Task { await orphanCleanupIfNeeded() }
        }
    }

    func refreshConfig() {
        let config = VaultConfig.load(from: activePaths)
        let primaryConfig = VaultConfig.load(from: VaultPaths(kind: .primary))
        isSetup = config.isSetup
        biometricsEnabled = config.biometricsEnabled
        autoLockSeconds = config.autoLockSeconds
        screenCaptureProtectionEnabled = config.screenCaptureProtectionEnabled
        pictureInPictureEnabled = config.pictureInPictureEnabled
        autoPictureInPictureEnabled = config.autoPictureInPictureEnabled
        airPlayEnabled = config.airPlayEnabled
        photoSlideshowSeconds = config.photoSlideshowSeconds
        videoPlaybackRate = config.videoPlaybackRate
        clipboardClearSeconds = config.clipboardClearSeconds
        tiltHideEnabled = config.tiltHideEnabled
        tiltHideStyle = config.tiltHideStyle
        panicModeEnabled = config.panicModeEnabled
        panicTriggers = config.panicTriggers
        panicDestination = config.panicDestination
        scientificModeEnabled = config.scientificModeEnabled
        omitCaptureDetails = config.omitCaptureDetails
        photoSlideshowTransition = config.photoSlideshowTransition
        decoyModeEnabled = primaryConfig.decoyModeEnabled
        decoyConfigured = VaultConfig.load(from: VaultPaths(kind: .decoy)).isSetup
        hasCompletedVaultIntro = primaryConfig.hasCompletedVaultIntro
        hasCompletedCalculatorCoach = primaryConfig.hasCompletedCalculatorCoach
        iCloudBackupEnabled = primaryConfig.iCloudBackupEnabled
    }

    /// Resolved once the vault is open, so Settings can show Face ID or Touch ID on its first frame.
    func refreshBiometricAvailability() {
        let context = LAContext()
        var error: NSError?
        let canEvaluate = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        biometryType = context.biometryType
        if canEvaluate || biometryType == .none {
            biometricUnavailableReason = nil
        } else {
            biometricUnavailableReason = error?.localizedDescription
                ?? "Biometrics are not available."
        }
    }

    // MARK: - Encrypted iCloud backup

    /// Turns on backup for the real vault, and the decoy too when one exists.
    ///
    /// The decoy's master key lives behind its own code, so the caller has to
    /// collect that code once. Without it the decoy simply is not backed up
    /// rather than being uploaded under weaker protection.
    func enableCloudBackup(recoveryKey: RecoveryKey, decoyCode: String?) async throws {
        guard isUnlocked, activeVaultKind == .primary else {
            throw SecurityError.sessionLocked
        }
        backupStatus.phase = .preparing
        isBusy = true
        keepScreenAwakeForBackup()
        defer {
            isBusy = false
            allowScreenSleepAfterBackup()
        }

        var keys: [VaultKind: SymmetricKey] = [:]
        var paths: [VaultKind: VaultPaths] = [:]

        keys[.primary] = try await primarySession.currentVMK()
        paths[.primary] = VaultPaths(kind: .primary)

        if let decoyCode, decoyConfigured {
            keys[.decoy] = try await decoySession.vaultMasterKey(forPassword: decoyCode)
            paths[.decoy] = VaultPaths(kind: .decoy)
        }

        await CloudBackupService.shared.attach(status: backupStatus)
        try await CloudBackupService.shared.enableBackup(
            recoveryKey: recoveryKey,
            vaultMasterKeys: keys,
            paths: paths
        )

        var config = VaultConfig.load(from: VaultPaths(kind: .primary))
        config.iCloudBackupEnabled = true
        try config.save(to: VaultPaths(kind: .primary))
        refreshConfig()
    }

    func backUpNow() async throws {
        guard isUnlocked, activeVaultKind == .primary, iCloudBackupEnabled else {
            throw SecurityError.backupNotConfigured
        }
        backupStatus.phase = .preparing
        isBusy = true
        keepScreenAwakeForBackup()
        defer {
            isBusy = false
            allowScreenSleepAfterBackup()
        }

        var paths: [VaultKind: VaultPaths] = [.primary: VaultPaths(kind: .primary)]
        if decoyConfigured { paths[.decoy] = VaultPaths(kind: .decoy) }

        await CloudBackupService.shared.attach(status: backupStatus)
        try await CloudBackupService.shared.backUpNow(paths: paths)
    }

    /// Looks for an existing backup before the user commits to anything.
    func findCloudBackup() async throws -> CloudRestoreService.Summary? {
        try await CloudRestoreService.shared.findBackup()
    }

    /// Rebuilds this device's vaults from iCloud.
    ///
    /// The recovery key opens the master key; the code the user had on their
    /// old iPhone is irrelevant, because its wrapped copy was never uploaded.
    /// A brand new `wrap.dat` is written from whatever code they choose here.
    func restoreFromCloudBackup(
        recoveryKey: RecoveryKey,
        newPassword: String,
        newDecoyPassword: String?
    ) async throws {
        guard !isSetup else { throw SecurityError.destinationVaultNotEmpty }
        isBusy = true
        keepScreenAwakeForBackup()
        defer {
            isBusy = false
            allowScreenSleepAfterBackup()
        }

        await CloudRestoreService.shared.attach(status: backupStatus)
        let backup = try await CloudRestoreService.shared.unlock(recoveryKey: recoveryKey)

        guard let primaryKey = backup.vaultMasterKeys[.primary] else {
            throw SecurityError.archiveIncomplete
        }

        var paths: [VaultKind: VaultPaths] = [.primary: VaultPaths(kind: .primary)]
        if backup.vaultMasterKeys[.decoy] != nil {
            paths[.decoy] = VaultPaths(kind: .decoy)
        }
        try await CloudRestoreService.shared.download(backup, into: paths)

        try await primarySession.adoptRestoredVaultMasterKey(
            primaryKey,
            newPassword: newPassword
        )

        if let decoyKey = backup.vaultMasterKeys[.decoy], let newDecoyPassword {
            guard newDecoyPassword != newPassword else {
                throw SecurityError.decoyPasswordMatchesPrimary
            }
            try await decoySession.adoptRestoredVaultMasterKey(
                decoyKey,
                newPassword: newDecoyPassword
            )
            await decoySession.lock()
        }

        var config = VaultConfig.load(from: VaultPaths(kind: .primary))
        if let subset = await CloudRestoreService.shared.restoredConfigSubset(backup) {
            subset.apply(to: &config)
        }
        // Only claim a decoy exists if one was actually rebuilt here.
        config.decoyModeEnabled = backup.vaultMasterKeys[.decoy] != nil && newDecoyPassword != nil
        config.iCloudBackupEnabled = true
        config.isSetup = true
        try config.save(to: VaultPaths(kind: .primary))

        refreshConfig()
        isUnlocked = true
        activeVaultKind = .primary
        route = .vault
        Haptics.success()
    }

    /// True when the backup being restored also contains a decoy vault, so
    /// the flow knows to ask for a second code.
    func cloudBackupContainsDecoy(recoveryKey: RecoveryKey) async throws -> Bool {
        let backup = try await CloudRestoreService.shared.unlock(recoveryKey: recoveryKey)
        return backup.vaultMasterKeys[.decoy] != nil
    }

    func disableCloudBackup() async throws {
        isBusy = true
        defer { isBusy = false }
        try await CloudBackupService.shared.disableBackup()
        CloudBackupStateStore.clear()
        CloudBackupStaging.removeAll()

        var config = VaultConfig.load(from: VaultPaths(kind: .primary))
        config.iCloudBackupEnabled = false
        try config.save(to: VaultPaths(kind: .primary))
        refreshConfig()
    }

    private var shouldSkipGuidance: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("--skip-vault-intro")
            || arguments.contains("--accessibility-smoke")
    }

    func presentCalculatorCoachIfNeeded() {
        guard !isShowingCalculatorCoach else { return }
        if shouldSkipGuidance {
            completeCalculatorCoach()
            return
        }
        guard !isSetup, !hasCompletedCalculatorCoach else { return }
        isShowingCalculatorCoach = true
    }

    func replayCalculatorCoach() {
        isShowingCalculatorCoach = true
    }

    func completeCalculatorCoach() {
        isShowingCalculatorCoach = false
        guard !hasCompletedCalculatorCoach else { return }
        hasCompletedCalculatorCoach = true
        persistCalculatorCoachCompletion()
    }

    func markMemoryEntryOpened() {
        hasOpenedMemoryEntry = true
        completeCalculatorCoach()
        CalculatorMemoryTip().invalidate(reason: .actionPerformed)
    }

    private func persistCalculatorCoachCompletion() {
        var config = VaultConfig.load(from: VaultPaths(kind: .primary))
        config.hasCompletedCalculatorCoach = true
        do {
            try config.save(to: VaultPaths(kind: .primary))
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func presentVaultIntroIfNeeded() {
        guard !isShowingVaultIntro else { return }
        if shouldSkipGuidance {
            completeVaultIntro()
            return
        }
        guard activeVaultKind == .primary, !hasCompletedVaultIntro else { return }
        isShowingVaultIntro = true
    }

    func replayVaultIntro() {
        isShowingVaultIntro = true
    }

    func dismissVaultIntroWithoutCompleting() {
        isShowingVaultIntro = false
    }

    func completeVaultIntro() {
        isShowingVaultIntro = false
        guard !hasCompletedVaultIntro else { return }
        hasCompletedVaultIntro = true
        var config = VaultConfig.load(from: VaultPaths(kind: .primary))
        config.hasCompletedVaultIntro = true
        do {
            try config.save(to: VaultPaths(kind: .primary))
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func beginSetup(with password: String) {
        pendingSetupPassword = password
        route = .setup
    }

    func consumePendingSetupPassword() -> String? {
        defer { pendingSetupPassword = nil }
        return pendingSetupPassword
    }

    func clearPendingSetupPassword() {
        pendingSetupPassword = nil
    }

    func dismissSetupToCalculator() {
        clearPendingSetupPassword()
        route = .calculator
    }

    func completeSetup(password: String, enableBiometrics: Bool) async throws {
        isBusy = true
        defer { isBusy = false }
        let outcome = try await primarySession.setup(password: password, enableBiometrics: enableBiometrics)
        refreshConfig()
        if enableBiometrics, !outcome.biometricsEnabled {
            statusMessage = String(localized: "Face ID could not be enabled: \(outcome.biometricFailure ?? String(localized: "unknown error")). You can retry from Settings.")
        }
        activeVaultKind = .primary
        isUnlocked = true
        route = .vault
        Haptics.success()
    }

    func unlock(password: String) async throws {
        guard !isLocking else { throw SecurityError.sessionLocked }
        isBusy = true
        defer { isBusy = false }
        do {
            try await primarySession.unlock(password: password, recordFailure: false)
            activeVaultKind = .primary
        } catch let error as SecurityError {
            guard case .invalidPassword = error else { throw error }
            let primaryConfig = VaultConfig.load(from: VaultPaths(kind: .primary))
            guard primaryConfig.decoyModeEnabled,
                  VaultConfig.load(from: VaultPaths(kind: .decoy)).isSetup else {
                try await primarySession.recordFailedUnlock()
                throw error
            }

            do {
                try await decoySession.unlock(password: password, recordFailure: false)
                activeVaultKind = .decoy
            } catch {
                try await primarySession.recordFailedUnlock()
                throw SecurityError.invalidPassword
            }
        }
        refreshConfig()
        isUnlocked = true
        route = .vault
        Haptics.success()
    }

    func unlockWithBiometrics() async throws {
        guard !isLocking else { throw SecurityError.sessionLocked }
        isBusy = true
        defer { isBusy = false }
        try await primarySession.unlockWithBiometrics()
        activeVaultKind = .primary
        refreshConfig()
        isUnlocked = true
        route = .vault
        Haptics.success()
    }

    func setupDecoy(password: String) async throws {
        guard isUnlocked, activeVaultKind == .primary else {
            throw SecurityError.sessionLocked
        }
        isBusy = true
        defer { isBusy = false }
        guard !VaultConfig.load(from: VaultPaths(kind: .decoy)).isSetup else {
            throw SecurityError.alreadySetup
        }
        if try await primarySession.passwordMatches(password) {
            throw SecurityError.decoyPasswordMatchesPrimary
        }
        try await decoySession.setup(password: password, enableBiometrics: false)
        var config = VaultConfig.load(from: VaultPaths(kind: .primary))
        config.decoyModeEnabled = true
        try config.save(to: VaultPaths(kind: .primary))
        refreshConfig()
    }

    func changeDecoyPassword(current: String, newPassword: String) async throws {
        guard isUnlocked, activeVaultKind == .primary else {
            throw SecurityError.sessionLocked
        }
        if try await primarySession.passwordMatches(newPassword) {
            throw SecurityError.decoyPasswordMatchesPrimary
        }
        try await decoySession.unlock(password: current, recordFailure: false)
        do {
            try await decoySession.changePassword(current: current, newPassword: newPassword)
            await decoySession.lock()
        } catch {
            await decoySession.lock()
            throw error
        }
    }

    func setDecoyModeEnabled(_ enabled: Bool) throws {
        guard activeVaultKind == .primary, decoyConfigured || !enabled else {
            throw SecurityError.notSetup
        }
        var config = VaultConfig.load(from: VaultPaths(kind: .primary))
        config.decoyModeEnabled = enabled
        try config.save(to: VaultPaths(kind: .primary))
        decoyModeEnabled = enabled
    }

    func changeActivePassword(current: String, newPassword: String) async throws {
        try await activeSession.changePassword(current: current, newPassword: newPassword)
    }

    func setActiveBiometricsEnabled(_ enabled: Bool) async throws {
        try await activeSession.setBiometricsEnabled(enabled)
    }

    func wipeActiveVault() async throws {
        try await activeSession.wipeVault()
        if activeVaultKind == .primary {
            activeVaultKind = .primary
        }
        refreshConfig()
    }

    func wipeDecoyVault() async throws {
        guard activeVaultKind == .primary else { throw SecurityError.sessionLocked }
        try await decoySession.wipeVault()
        var config = VaultConfig.load(from: VaultPaths(kind: .primary))
        config.decoyModeEnabled = false
        try config.save(to: VaultPaths(kind: .primary))
        refreshConfig()
    }

    func lockNow() async {
        guard !isLocking else { return }
        VaultPictureInPictureController.log.info("lockNow presence=\(String(describing: VaultPictureInPictureController.presence))")
        isLocking = true
        isBusy = true
        defer {
            isLocking = false
            isBusy = false
        }

        NotificationCenter.default.post(name: .vaultDidLock, object: nil)
        SnapshotShield.shared.setArmed(false)

        systemInteractionDepth = 0
        backgroundedAt = nil
        SecurePasteboard.clear()
        allowScreenSleepAfterBackup()

        // No animation: a cross-fade from the vault to the calculator leaves frames with
        // real content on screen, and those frames can end up in the app-switcher snapshot.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isUnlocked = false
            activeVaultKind = .primary
            isShowingVaultIntro = false
            refreshConfig()
            route = .calculator
            statusMessage = nil
        }
        CalcAccessibility.announce(String(localized: "Vault locked"))

        await primarySession.lock()
        await decoySession.lock()
        let preserve = VaultVideoOutput.shouldPreservePlayback(
            pictureInPicturePresence: VaultPictureInPictureController.presence
        )
        if !preserve {
            VaultPictureInPictureController.stopForSecurity()
        }
        await VaultTemporaryFiles.shared.removeAll(
            keeping: preserve ? VaultPictureInPictureController.filesToKeep : []
        )
    }

    func activatePanicMode() {
        guard isUnlocked, route == .vault else { return }

        let destination = panicDestination
        Task { @MainActor in
            VaultPictureInPictureController.stopForSecurity()
            await lockNow()
            // Do not open another app until the VMK and plaintext temporary files are gone.
            destination.openOrFallback()
        }
    }

    /// Exercises the visible panic response without launching an external app.
    func testPanicMode() {
        guard isUnlocked, route == .vault else { return }
        Task {
            VaultPictureInPictureController.stopForSecurity()
            await lockNow()
        }
    }

    /// Backup and restore read `FileProtectionType.complete` files. If the
    /// iPhone sleeps, those files become unreadable and the upload stops.
    private func keepScreenAwakeForBackup() {
        UIApplication.shared.isIdleTimerDisabled = true
    }

    private func allowScreenSleepAfterBackup() {
        UIApplication.shared.isIdleTimerDisabled = false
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
        let pictureInPicture = VaultPictureInPictureController.shared
        VaultPictureInPictureController.log.info(
            "scenePhase=\(String(describing: phase)) appState=\(UIApplication.shared.applicationState.rawValue) presence=\(String(describing: VaultPictureInPictureController.presence)) holds=\(pictureInPicture.holdsPlayback) wantsRestore=\(pictureInPicture.wantsInlineRestore) suppress=\(self.suppressPictureInPictureLock)"
        )
        let keepVisible = UIApplication.shared.applicationState == .active
            || pictureInPicture.holdsPlayback
            || pictureInPicture.wantsInlineRestore
            || suppressPictureInPictureLock
        if keepVisible {
            isObscured = false
            if UIApplication.shared.applicationState == .active {
                SnapshotShield.shared.hide()
            }
        } else {
            isObscured = VaultVideoOutput.shouldConcealVault(
                scenePhaseIsActive: phase == .active,
                pictureInPicturePresence: VaultPictureInPictureController.presence
            )
        }

        switch phase {
        case .inactive:
            break

        case .background:
            if pictureInPicture.holdsPlayback || suppressPictureInPictureLock {
                scheduleLockIfStillLeftBehind()
                break
            }
            SecurePasteboard.clear()
            guard isUnlocked else {
                Task { await VaultTemporaryFiles.shared.removeAll() }
                break
            }
            if systemInteractionDepth > 0 {
                backgroundedAt = Date()
                let keep = VaultPictureInPictureController.filesToKeep
                Task { await VaultTemporaryFiles.shared.removeAll(keeping: keep) }
            } else {
                Task { await lockIfStillInBackground() }
            }

        case .active:
            pictureInPicture.noteSceneActive()
            isObscured = false
            SnapshotShield.shared.hide()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                guard UIApplication.shared.applicationState == .active else { return }
                suppressPictureInPictureLock = false
            }
            if let left = backgroundedAt {
                backgroundedAt = nil
                if isUnlocked, Date().timeIntervalSince(left) > Double(autoLockSeconds) {
                    Task { await lockNow() }
                }
            }

        @unknown default:
            break
        }
    }

    /// Picture in Picture reports a background transition when the window opens or closes.
    /// Lock only if the app is still gone after that transition.
    func suppressLockForPictureInPictureReturn() {
        suppressPictureInPictureLock = true
        isObscured = false
        SnapshotShield.shared.hide()
    }

    private func scheduleLockIfStillLeftBehind() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            await lockIfStillInBackground()
        }
    }

    private func lockIfStillInBackground() async {
        guard UIApplication.shared.applicationState == .background else {
            isObscured = false
            SnapshotShield.shared.hide()
            return
        }
        guard !VaultPictureInPictureController.shared.holdsPlayback else { return }
        guard isUnlocked, systemInteractionDepth == 0 else { return }
        await lockNow()
    }

    func updateAutoLockSeconds(_ seconds: Int) throws {
        var config = VaultConfig.load(from: activePaths)
        config.autoLockSeconds = seconds
        try config.save(to: activePaths)
        autoLockSeconds = seconds
    }

    private func orphanCleanupIfNeeded() async {
        let config = VaultConfig.load(from: VaultPaths(kind: .primary))
        if !config.isSetup {
            try? await KeychainStore.shared.wipeAll()
        }
    }
}
