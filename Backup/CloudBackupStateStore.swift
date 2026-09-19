import Foundation
import CloudKit
import OSLog

/// Persists `CKSyncEngine`'s sync bookkeeping between launches.
///
/// This is what makes an interrupted 50 GB upload resume instead of starting
/// over. It holds server change tokens and the pending-change queue — no vault
/// contents and no key material — but it lives beside the vault and is
/// excluded from device backup all the same.
enum CloudBackupStateStore {
    private static let log = Logger(subsystem: "com.filesafe.calc", category: "CloudBackup")

    private static var fileURL: URL {
        CloudBackupStaging.root.appendingPathComponent("sync-state.dat")
    }

    static func load() -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        do {
            return try JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
        } catch {
            // A corrupt or stale state file must not wedge backup forever.
            // Dropping it costs a full re-scan, which is recoverable.
            log.error("Discarding unreadable sync state")
            clear()
            return nil
        }
    }

    static func save(_ state: CKSyncEngine.State.Serialization) {
        do {
            try CloudBackupStaging.ensureRoot()
            try JSONEncoder().encode(state).write(to: fileURL, options: [.atomic])
        } catch {
            log.error("Could not persist sync state")
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
