import Foundation

enum SecurityError: Error, LocalizedError, Sendable {
    case keyDerivationFailed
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
    case secureEnclaveUnavailable
    case accessControlCreationFailed(String)
    case invalidFolder(String)
    case photoLibraryAccessDenied
    case cameraUnavailable
    case cameraAccessDenied
    case unsupportedFile
    case previewUnavailable
    case textPreviewTooLarge

    var errorDescription: String? {
        switch self {
        case .keyDerivationFailed: return "Could not derive encryption key."
        case .encryptionFailed: return "Encryption failed."
        case .decryptionFailed: return "Decryption failed."
        case .invalidPassword: return "Incorrect password."
        case .decoyPasswordMatchesPrimary: return "The decoy code must be different from the real vault code."
        case .keychain(let status): return "Keychain error (\(status))."
        case .notSetup: return "Vault is not set up."
        case .alreadySetup: return "Vault is already set up."
        case .biometricsUnavailable: return "Biometrics unavailable."
        case .biometricsNotEnabled: return "Biometrics not enabled."
        case .biometricsCancelled: return "Biometric unlock was cancelled."
        case .biometricsFailed: return "Biometric unlock failed. Try again or use your code."
        case .sessionLocked: return "Session is locked."
        case .fileNotFound: return "File not found."
        case .invalidBlob: return "Invalid encrypted data."
        case .rateLimited(let seconds): return "Too many attempts. Try again in \(seconds)s."
        case .secureEnclaveUnavailable: return "Secure Enclave unavailable."
        case .accessControlCreationFailed(let reason): return "Could not create biometric protection: \(reason)"
        case .invalidFolder(let reason): return reason
        case .photoLibraryAccessDenied:
            // iOS only prompts once, so after a denial the user has to be sent to Settings.
            return "Photos access is off. Turn it on in Settings › Privacy & Security › Photos to save items back to your library."
        case .cameraUnavailable:
            return "Camera isn’t available on this device."
        case .cameraAccessDenied:
            return "Camera access is off. Turn it on in Settings › Privacy & Security › Camera to take photos and videos."
        case .unsupportedFile:
            return "This item is not a regular file or is not supported."
        case .previewUnavailable:
            return "A preview is not available for this file."
        case .textPreviewTooLarge:
            return "This text file is too large to preview safely. You can still share or export it."
        }
    }
}
