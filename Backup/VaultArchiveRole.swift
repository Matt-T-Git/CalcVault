import Foundation

/// The kind of file a `VaultArchiveEntry` points at within a vault directory.
///
/// Ordering is significant: archive entries sort by role first so that a
/// receiver always sees key material and the manifest before any payload.
enum VaultArchiveRole: String, Codable, Sendable, CaseIterable, Comparable {
    /// `salt.dat` — PBKDF2 salt for the code-derived KEK.
    case keySalt
    /// `wrap.dat` — the vault master key sealed under the code-derived KEK.
    case keyWrap
    /// `manifest.enc` — the encrypted item and folder index.
    case manifest
    /// `blobs/{uuid}` — an encrypted item payload.
    case blob
    /// `thumbs/{uuid}` — an encrypted thumbnail.
    case thumb

    private var sortIndex: Int {
        switch self {
        case .keySalt: 0
        case .keyWrap: 1
        case .manifest: 2
        case .blob: 3
        case .thumb: 4
        }
    }

    /// True when the role identifies a specific vault item rather than
    /// vault-wide material.
    var isItemScoped: Bool {
        switch self {
        case .blob, .thumb: true
        case .keySalt, .keyWrap, .manifest: false
        }
    }

    /// Key material is handled separately everywhere: never uploaded to
    /// iCloud at all, and sent as its own message during a device transfer.
    var isKeyMaterial: Bool {
        switch self {
        case .keyWrap, .keySalt: true
        case .manifest, .blob, .thumb: false
        }
    }

    static func < (lhs: VaultArchiveRole, rhs: VaultArchiveRole) -> Bool {
        lhs.sortIndex < rhs.sortIndex
    }
}
