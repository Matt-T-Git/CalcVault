import Foundation

enum SecurityError: Error, LocalizedError, Sendable {
    case keyDerivationFailed
    case passwordTooShort
    case encryptionFailed
    case decryptionFailed
    case invalidPassword
    case decoyPasswordMatchesPrimary
    case keychain(OSStatus)
    case notSetup
    case alreadySetup
    case biometricsUnavailable
    case biometricsNotEnabled
    case biometricsCancelled
    case biometricsFailed
    case sessionLocked
    case fileNotFound
    case fileUnreadable
    case invalidBlob
    case rateLimited(secondsRemaining: Int)
    case accessControlCreationFailed(String)
    case invalidFolder(String)
    case photoLibraryAccessDenied
    case cameraUnavailable
    case cameraAccessDenied
    case unsupportedFile
    case previewUnavailable
    case textPreviewTooLarge
    case invalidMetadata(String)
    case linkNotMedia
    case linkDownloadFailed
    case passwordOptionsEmpty

    // Backup and transfer
    case invalidRecoveryKey
    case recoveryKeyMismatch
    case backupNotConfigured
    case iCloudAccountUnavailable
    case iCloudRestricted
    case iCloudTemporarilyUnavailable
    case iCloudUnreachable
    case iCloudQuotaExceeded
    case archiveIncomplete
    case destinationVaultNotEmpty
    case insufficientStorage(neededBytes: Int64)
    case incompatibleTransferVersion
    case transferCancelled
    case peerDisconnected
    case pairingFailed(String)
    case transferFailed(String)

    var errorDescription: String? {
        switch self {
        case .keyDerivationFailed:
            String(localized: "Could not derive encryption key.")
        case .passwordTooShort:
            String(localized: "Use at least 8 characters for your code.")
        case .encryptionFailed:
            String(localized: "Encryption failed.")
        case .decryptionFailed:
            String(localized: "Decryption failed.")
        case .invalidPassword:
            String(localized: "Incorrect password.")
        case .decoyPasswordMatchesPrimary:
            String(localized: "The decoy code must be different from the real vault code.")
        case .keychain(let status):
            String(localized: "Keychain error (\(status)).")
        case .notSetup:
            String(localized: "Vault is not set up.")
        case .alreadySetup:
            String(localized: "Vault is already set up.")
        case .biometricsUnavailable:
            String(localized: "Biometrics unavailable.")
        case .biometricsNotEnabled:
            String(localized: "Biometrics not enabled.")
        case .biometricsCancelled:
            String(localized: "Biometric unlock was cancelled.")
        case .biometricsFailed:
            String(localized: "Biometric unlock failed. Try again or use your code.")
        case .sessionLocked:
            String(localized: "Session is locked.")
        case .fileNotFound:
            String(localized: "File not found.")
        case .fileUnreadable:
            String(localized: "Couldn’t read a file. Unlock this \(CurrentDevice.name) and try again.")
        case .invalidBlob:
            String(localized: "Invalid encrypted data.")
        case .rateLimited(let seconds):
            String(localized: "Too many attempts. Try again in \(seconds) seconds.")
        case .accessControlCreationFailed(let reason):
            String(localized: "Could not create biometric protection: \(reason)")
        case .invalidFolder(let reason):
            reason
        case .photoLibraryAccessDenied:
            String(localized: "Photos access is off. Open Settings to allow Photos access so you can save items back to your library.")
        case .cameraUnavailable:
            String(localized: "Camera isn’t available on this device.")
        case .cameraAccessDenied:
            String(localized: "Camera access is off. Open Settings to allow Camera access so you can take photos and videos.")
        case .unsupportedFile:
            String(localized: "This item is not a regular file or is not supported.")
        case .previewUnavailable:
            String(localized: "A preview is not available for this file.")
        case .textPreviewTooLarge:
            String(localized: "This text file is too large to preview safely. You can still share or export it.")
        case .invalidMetadata(let reason):
            reason
        case .linkNotMedia:
            String(localized: "That link is not a photo or video.")
        case .linkDownloadFailed:
            String(localized: "That link couldn’t be downloaded.")
        case .passwordOptionsEmpty:
            String(localized: "Turn on at least one character type.")
        case .invalidRecoveryKey:
            String(localized: "That recovery key isn’t right. Check it and try again.")
        case .recoveryKeyMismatch:
            String(localized: "That doesn’t match the recovery key you were shown.")
        case .backupNotConfigured:
            String(localized: "Turn on iCloud backup first.")
        case .iCloudAccountUnavailable:
            String(localized: "Sign in to iCloud and turn on iCloud Drive in Settings to use backup.")
        case .iCloudRestricted:
            String(localized: "iCloud is restricted on this \(CurrentDevice.name), so backup can’t run.")
        case .iCloudTemporarilyUnavailable:
            String(localized: "iCloud is temporarily unavailable. Try again in a moment.")
        case .iCloudUnreachable:
            String(localized: "Couldn’t reach iCloud. Check your connection and try again.")
        case .iCloudQuotaExceeded:
            String(localized: "Your iCloud storage is full. Free up space, then try again.")
        case .archiveIncomplete:
            String(localized: "Some files didn’t arrive correctly, so nothing was changed.")
        case .destinationVaultNotEmpty:
            String(localized: "This \(CurrentDevice.name) already has calculator memory. Erase it before transferring.")
        case .insufficientStorage(let neededBytes):
            String(localized: "There isn’t enough space on this \(CurrentDevice.name) for the transfer. Free at least \(neededBytes.formatted(.byteCount(style: .file))), then try again.")
        case .incompatibleTransferVersion:
            String(localized: "These devices are running different versions. Update both, then try again.")
        case .transferCancelled:
            String(localized: "Transfer cancelled.")
        case .peerDisconnected:
            String(localized: "Lost the connection to your other device.")
        case .pairingFailed(let reason):
            reason
        case .transferFailed(let reason):
            reason
        }
    }
}
