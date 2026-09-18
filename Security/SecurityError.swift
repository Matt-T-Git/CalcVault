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
        }
    }
}
