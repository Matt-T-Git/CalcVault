import Foundation
import CryptoKit

/// Streaming SHA-256 over already-encrypted files.
///
/// Used to prove an archive arrived intact. AES-GCM already authenticates each
/// blob's contents, but that only helps once you hold the key and try to open
/// it. These digests let a receiver verify the right set of bytes landed
/// before anything is unlocked.
enum CiphertextDigest {
    /// Matches `CryptoEngine`'s chunk size so large-file work reads uniformly.
    static let readChunkSize = 1024 * 1024

    /// Hashes a file without loading it into memory.
    ///
    /// Cooperatively cancellable: a 50 GB vault spends most of its time here,
    /// so an abandoned transfer must not keep grinding.
    static func hex(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            try Task.checkCancellation()
            let chunk = try handle.read(upToCount: readChunkSize) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().hexString
    }

    static func hex(of data: Data) -> String {
        SHA256.hash(data: data).hexString
    }
}

extension Digest {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
