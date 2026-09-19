import Foundation
import CryptoKit

/// A deterministic description of everything that must move for a backup or
/// transfer to be considered complete.
///
/// The receiver rebuilds this from what actually landed and compares digests.
/// A partial transfer can therefore never be mistaken for a finished one.
struct VaultArchiveManifest: Codable, Sendable, Equatable {
    static let currentVersion = 1

    let version: Int
    /// Always sorted. Construct through `init(entries:)` to guarantee it.
    let entries: [VaultArchiveEntry]

    init(entries: [VaultArchiveEntry], version: Int = VaultArchiveManifest.currentVersion) {
        self.version = version
        self.entries = entries.sorted()
    }

    var totalByteSize: Int64 {
        entries.reduce(0) { $0 + $1.byteSize }
    }

    /// Number of payload files, which is what progress UI counts.
    var fileCount: Int {
        entries.count { $0.role == .blob }
    }

    var vaultKinds: [VaultKind] {
        var seen: [VaultKind] = []
        for entry in entries where !seen.contains(entry.vaultKind) {
            seen.append(entry.vaultKind)
        }
        return seen
    }

    func entries(for kind: VaultKind) -> [VaultArchiveEntry] {
        entries.filter { $0.vaultKind == kind }
    }

    /// SHA-256 over the canonical lines, prefixed with the version so that a
    /// future schema change can never collide with this one.
    var digest: String {
        var hasher = SHA256()
        hasher.update(data: Data("VaultArchiveManifest.v\(version)\n".utf8))
        for entry in entries {
            hasher.update(data: Data("\(entry.canonicalLine)\n".utf8))
        }
        return hasher.finalize().hexString
    }

    /// Entries present here but missing or altered in `other`.
    func discrepancies(against other: VaultArchiveManifest) -> [VaultArchiveEntry] {
        let lookup = Dictionary(
            other.entries.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return entries.filter { expected in
            guard let actual = lookup[expected.id] else { return true }
            return actual.byteSize != expected.byteSize || actual.sha256 != expected.sha256
        }
    }
}
