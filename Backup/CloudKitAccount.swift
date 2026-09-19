import CloudKit
import OSLog

/// Interprets `CKContainer.accountStatus()` for backup and restore.
///
/// A signed-in Apple ID is not enough. CloudKit often returns
/// `.couldNotDetermine` on the first call after a new container is
/// provisioned, and `accountStatus()` itself can throw when the container
/// is not on the server yet. The previous check treated all of that as
/// "not signed in."
enum CloudKitAccount {
    /// Throws only when CloudKit has a definite reason backup cannot start.
    /// `.couldNotDetermine` is retried, then allowed through so the real
    /// CloudKit operation can succeed or fail with a useful error.
    static func requireAvailable(_ container: CKContainer, log: Logger) async throws {
        let status: CKAccountStatus
        do {
            status = try await resolvedStatus(of: container)
        } catch {
            log.error("CloudKit accountStatus failed: \(error.localizedDescription, privacy: .public)")
            throw mappedAccountError(error)
        }

        switch status {
        case .available:
            return
        case .couldNotDetermine:
            log.warning("CloudKit account status could not be determined; continuing")
            return
        case .noAccount:
            throw SecurityError.iCloudAccountUnavailable
        case .restricted:
            throw SecurityError.iCloudRestricted
        case .temporarilyUnavailable:
            throw SecurityError.iCloudTemporarilyUnavailable
        @unknown default:
            log.warning("Unknown CloudKit account status; continuing")
            return
        }
    }

    /// Maps a status onto a user-facing error, or `nil` when backup should
    /// proceed. Visible to tests so we cannot silently regress to treating
    /// `.couldNotDetermine` as signed out.
    static func error(for status: CKAccountStatus) -> SecurityError? {
        switch status {
        case .available, .couldNotDetermine:
            nil
        case .noAccount:
            .iCloudAccountUnavailable
        case .restricted:
            .iCloudRestricted
        case .temporarilyUnavailable:
            .iCloudTemporarilyUnavailable
        @unknown default:
            nil
        }
    }

    static func userMessage(for error: Error) -> String {
        if let security = error as? SecurityError {
            return security.errorDescription ?? error.localizedDescription
        }
        guard let ckError = error as? CKError else {
            return error.localizedDescription
        }
        switch ckError.code {
        case .quotaExceeded:
            return SecurityError.iCloudQuotaExceeded.errorDescription ?? ""
        case .notAuthenticated:
            return SecurityError.iCloudAccountUnavailable.errorDescription ?? ""
        case .managedAccountRestricted:
            return SecurityError.iCloudRestricted.errorDescription ?? ""
        case .networkFailure, .networkUnavailable:
            return String(localized: "No connection to iCloud. Backup will continue when you’re back online.")
        default:
            return String(localized: "Backup didn’t finish. Try again.")
        }
    }

    private static func resolvedStatus(of container: CKContainer) async throws -> CKAccountStatus {
        let first = try await container.accountStatus()
        guard first == .couldNotDetermine else { return first }
        try await Task.sleep(for: .milliseconds(500))
        try Task.checkCancellation()
        return try await container.accountStatus()
    }

    private static func mappedAccountError(_ error: Error) -> Error {
        if let security = error as? SecurityError { return security }
        guard let ckError = error as? CKError else {
            return SecurityError.iCloudUnreachable
        }
        switch ckError.code {
        case .notAuthenticated:
            return SecurityError.iCloudAccountUnavailable
        case .managedAccountRestricted:
            return SecurityError.iCloudRestricted
        case .networkFailure, .networkUnavailable:
            return SecurityError.iCloudUnreachable
        default:
            return SecurityError.iCloudUnreachable
        }
    }
}
