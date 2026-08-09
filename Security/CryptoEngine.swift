import Foundation
import CryptoKit

/// AES-256-GCM file encryption with per-file HKDF keys from the vault master key.
actor CryptoEngine {
    static let shared = CryptoEngine()

    private let chunkSize = 1024 * 1024 // 1 MB

    func generateVaultMasterKey() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }

    func wrapKey(_ key: SymmetricKey, using kek: SymmetricKey) throws -> Data {
        let keyData = key.withUnsafeBytes { Data($0) }
        defer { /* SymmetricKey zeros on deinit; temporary Data lives briefly */ }
        let sealed = try AES.GCM.seal(keyData, using: kek)
        guard let combined = sealed.combined else {
            throw SecurityError.encryptionFailed
        }
        return combined
    }

    func unwrapKey(_ wrapped: Data, using kek: SymmetricKey) throws -> SymmetricKey {
        do {
            let box = try AES.GCM.SealedBox(combined: wrapped)
            let keyData = try AES.GCM.open(box, using: kek)
            return SymmetricKey(data: keyData)
        } catch {
            throw SecurityError.invalidPassword
        }
    }

    func fileKey(vmk: SymmetricKey, fileID: UUID) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: vmk,
            salt: Data("Calc.FEK.v1".utf8),
            info: Data(fileID.uuidString.utf8),
            outputByteCount: 32
        )
    }

    func encrypt(_ plaintext: Data, using key: SymmetricKey) throws -> Data {
        do {
            let sealed = try AES.GCM.seal(plaintext, using: key)
            guard let combined = sealed.combined else {
                throw SecurityError.encryptionFailed
            }
            return combined
        } catch {
            throw SecurityError.encryptionFailed
        }
    }

    func decrypt(_ ciphertext: Data, using key: SymmetricKey) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: ciphertext)
            return try AES.GCM.open(box, using: key)
        } catch {
            throw SecurityError.decryptionFailed
        }
    }

    /// Encrypts a file from disk in one shot for moderate sizes; large video path uses same AES-GCM over streamed read into memory-efficient chunks assembled as sealed boxes per chunk.
    func encryptFile(at sourceURL: URL, to destinationURL: URL, using key: SymmetricKey) throws {
        let data = try Data(contentsOf: sourceURL, options: [.mappedIfSafe])
        let encrypted = try encrypt(data, using: key)
        try encrypted.write(to: destinationURL, options: [.atomic])
    }

    func decryptFile(at sourceURL: URL, using key: SymmetricKey) throws -> Data {
        let data = try Data(contentsOf: sourceURL, options: [.mappedIfSafe])
        return try decrypt(data, using: key)
    }

    /// Chunked sealed-box container: [UInt32 big-endian chunk count][for each: UInt32 len][combined sealed box...]
    func encryptLargeFile(at sourceURL: URL, to destinationURL: URL, using key: SymmetricKey) throws {
        let handle = try FileHandle(forReadingFrom: sourceURL)
        defer { try? handle.close() }

        var chunks: [Data] = []
        while true {
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }
            let sealed = try encrypt(chunk, using: key)
            chunks.append(sealed)
            if chunk.count < chunkSize { break }
        }

        var output = Data()
        var count = UInt32(chunks.count).bigEndian
        withUnsafeBytes(of: &count) { output.append(contentsOf: $0) }
        for chunk in chunks {
            var len = UInt32(chunk.count).bigEndian
            withUnsafeBytes(of: &len) { output.append(contentsOf: $0) }
            output.append(chunk)
        }
        try output.write(to: destinationURL, options: [.atomic])
    }

    func decryptLargeFile(at sourceURL: URL, using key: SymmetricKey) throws -> Data {
        let data = try Data(contentsOf: sourceURL, options: [.mappedIfSafe])
        guard data.count >= 4 else { throw SecurityError.invalidBlob }

        var offset = 0
        let count: UInt32 = data.subdata(in: offset..<offset+4).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        offset += 4

        var plaintext = Data()
        for _ in 0..<count {
            guard offset + 4 <= data.count else { throw SecurityError.invalidBlob }
            let len = Int(data.subdata(in: offset..<offset+4).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian })
            offset += 4
            guard offset + len <= data.count else { throw SecurityError.invalidBlob }
            let sealed = data.subdata(in: offset..<offset+len)
            offset += len
            plaintext.append(try decrypt(sealed, using: key))
        }
        return plaintext
    }
}
