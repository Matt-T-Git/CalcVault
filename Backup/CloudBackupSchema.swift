import Foundation
import CloudKit

/// Record types, field names and zone layout for the encrypted iCloud backup.
///
/// Nothing here holds plaintext. Payload assets are the vault's existing
/// AES-GCM ciphertext copied verbatim, and the only key material is the vault
/// master key sealed under the user's recovery key.
///
/// `wrap.dat` and `salt.dat` are deliberately never uploaded. They seal the
/// master key under the user's code, and a code is short enough to brute
/// force offline once an attacker holds a copy of the file.
enum CloudBackupSchema {
    static let containerIdentifier = "iCloud.com.filesafe.calc"
    static let version = 1

    /// A zone per vault, so turning backup off for one is a single zone delete.
    static func zoneID(for kind: VaultKind) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: "vault-\(kind.rawValue)", ownerName: CKCurrentUserDefaultName)
    }

    static func vaultKind(for zoneID: CKRecordZone.ID) -> VaultKind? {
        VaultKind.allCases.first { zoneID.zoneName == "vault-\($0.rawValue)" }
    }

    /// CloudKit rejects assets past roughly 250 MB, and a vault holding 4K
    /// video will exceed that. Splitting at 128 MB stays clear of the limit
    /// and gives resume a useful granularity.
    static let maximumPartByteSize: Int64 = 128 * 1024 * 1024

    static func partCount(forByteSize size: Int64) -> Int {
        guard size > maximumPartByteSize else { return 1 }
        return Int((size + maximumPartByteSize - 1) / maximumPartByteSize)
    }

    enum RecordType {
        static let meta = "BackupMeta"
        static let object = "VaultObject"
        static let objectPart = "VaultObjectPart"
    }

    enum MetaField {
        static let schemaVersion = "schemaVersion"
        /// The vault master key sealed under HKDF(recovery key). The only key
        /// material in the container, and useless without the recovery key.
        static let recoveryWrappedVMK = "recoveryWrappedVMK"
        /// Serialized `VaultArchiveManifest`, as an asset because a large
        /// vault pushes it past the 1 MB record ceiling.
        static let archiveManifest = "archiveManifest"
        static let archiveDigest = "archiveDigest"
        static let itemCount = "itemCount"
        static let totalBytes = "totalBytes"
        static let updatedAt = "updatedAt"
        /// Preferences, encrypted under a key derived from the vault master
        /// key. Never the raw config.plist, which would expose whether a
        /// decoy vault exists and where panic mode escapes to.
        static let encryptedConfig = "encryptedConfig"
    }

    enum ObjectField {
        static let role = "role"
        static let ciphertextSHA256 = "ciphertextSHA256"
        static let byteSize = "byteSize"
        static let partCount = "partCount"
        /// Present only when `partCount` is 1.
        static let payload = "payload"
    }

    enum PartField {
        static let objectRecordName = "objectRecordName"
        static let partIndex = "partIndex"
        static let payload = "payload"
        static let sha256 = "sha256"
    }

    // MARK: - Record identity

    static let metaRecordName = "meta"
    private static let manifestRecordName = "manifest"

    static func metaRecordID(for kind: VaultKind) -> CKRecord.ID {
        CKRecord.ID(recordName: metaRecordName, zoneID: zoneID(for: kind))
    }

    /// Stable record name for an archive entry, so re-running a backup
    /// updates records in place rather than duplicating them.
    static func objectRecordName(for entry: VaultArchiveEntry) -> String {
        guard let fileID = entry.fileID else { return manifestRecordName }
        return "\(entry.role.rawValue)-\(fileID.uuidString)"
    }

    static func objectRecordID(for entry: VaultArchiveEntry) -> CKRecord.ID {
        CKRecord.ID(
            recordName: objectRecordName(for: entry),
            zoneID: zoneID(for: entry.vaultKind)
        )
    }

    static func partRecordID(
        objectRecordName: String,
        partIndex: Int,
        kind: VaultKind
    ) -> CKRecord.ID {
        CKRecord.ID(
            recordName: "\(objectRecordName)#\(partIndex)",
            zoneID: zoneID(for: kind)
        )
    }

    /// Roles that belong in iCloud. Key material is filtered out here rather
    /// than at each call site so it cannot be uploaded by accident.
    static func isBackedUp(_ role: VaultArchiveRole) -> Bool {
        !role.isKeyMaterial
    }
}
