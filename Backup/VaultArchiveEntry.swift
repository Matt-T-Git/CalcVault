import Foundation

/// One already-encrypted file in a vault, described without decrypting it.
///
/// Both the iCloud backup and the device transfer move these bytes verbatim,
/// so every field here describes ciphertext. Nothing in this type requires the
/// vault to be unlocked, which is what lets the decoy vault participate
/// without its code.
struct VaultArchiveEntry: Codable, Sendable, Hashable, Identifiable {
    let vaultKind: VaultKind
    let role: VaultArchiveRole
    /// The item this file belongs to, or `nil` for vault-wide material.
    let fileID: UUID?
    let byteSize: Int64
    /// Lowercase hex SHA-256 of the ciphertext, or `nil` when the entry was
    /// enumerated without digests.
    let sha256: String?

    var id: String {
        if let fileID {
            "\(vaultKind.rawValue)/\(role.rawValue)/\(fileID.uuidString)"
        } else {
            "\(vaultKind.rawValue)/\(role.rawValue)"
        }
    }

    /// Stable one-line description used to build the archive digest.
    ///
    /// Deliberately hand-rolled rather than derived from `Codable`, because
    /// `JSONEncoder` gives no key-ordering guarantee across OS versions and
    /// this string has to hash identically on both devices.
    var canonicalLine: String {
        "\(id)\t\(byteSize)\t\(sha256 ?? "-")"
    }

    /// Copy with a digest filled in after the file is hashed for upload.
    func withSHA256(_ digest: String) -> VaultArchiveEntry {
        VaultArchiveEntry(
            vaultKind: vaultKind,
            role: role,
            fileID: fileID,
            byteSize: byteSize,
            sha256: digest
        )
    }

    /// Resolves the on-disk location of this entry for a given vault layout.
    func url(in paths: VaultPaths) -> URL {
        switch role {
        case .keySalt:
            paths.saltFile
        case .keyWrap:
            paths.wrapFile
        case .manifest:
            paths.manifestFile
        case .blob:
            paths.blobURL(for: fileID ?? UUID())
        case .thumb:
            paths.thumbURL(for: fileID ?? UUID())
        }
    }
}

extension VaultArchiveEntry: Comparable {
    /// Deterministic ordering: vault, then role, then item id.
    static func < (lhs: VaultArchiveEntry, rhs: VaultArchiveEntry) -> Bool {
        if lhs.vaultKind != rhs.vaultKind {
            return lhs.vaultKind.rawValue < rhs.vaultKind.rawValue
        }
        if lhs.role != rhs.role {
            return lhs.role < rhs.role
        }
        return (lhs.fileID?.uuidString ?? "") < (rhs.fileID?.uuidString ?? "")
    }
}
