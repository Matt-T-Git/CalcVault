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

    /// Encrypts a file from disk in one shot for moderate sizes.
    func encryptFile(at sourceURL: URL, to destinationURL: URL, using key: SymmetricKey) throws {
        let data = try Data(contentsOf: sourceURL, options: [.mappedIfSafe])
        let encrypted = try encrypt(data, using: key)
        try encrypted.write(to: destinationURL, options: [.atomic])
    }

    func decryptFile(at sourceURL: URL, using key: SymmetricKey) throws -> Data {
        let data = try Data(contentsOf: sourceURL, options: [.mappedIfSafe])
        return try decrypt(data, using: key)
    }

    func decryptFile(at sourceURL: URL, to destinationURL: URL, using key: SymmetricKey) throws {
        let plaintext = try decryptFile(at: sourceURL, using: key)
        try plaintext.write(to: destinationURL, options: [.atomic, .completeFileProtection])
    }

    /// Chunked sealed-box container: [UInt32 big-endian chunk count][for each: UInt32 len][combined sealed box...]
    func encryptLargeFile(at sourceURL: URL, to destinationURL: URL, using key: SymmetricKey) throws {
        let size = try sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let chunkCount = UInt32((size + chunkSize - 1) / chunkSize)
        let input = try FileHandle(forReadingFrom: sourceURL)
        defer { try? input.close() }

        FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
        let output = try FileHandle(forWritingTo: destinationURL)
        do {
            try output.write(contentsOf: encodedUInt32(chunkCount))
            while true {
                try Task.checkCancellation()
                let chunk = try input.read(upToCount: chunkSize) ?? Data()
                if chunk.isEmpty { break }
                let sealed = try encrypt(chunk, using: key)
                try output.write(contentsOf: encodedUInt32(UInt32(sealed.count)))
                try output.write(contentsOf: sealed)
            }
            try output.synchronize()
            try output.close()
        } catch {
            try? output.close()
            try? FileManager.default.removeItem(at: destinationURL)
            throw error
        }
    }

    func decryptLargeFile(at sourceURL: URL, using key: SymmetricKey) throws -> Data {
        let input = try FileHandle(forReadingFrom: sourceURL)
        defer { try? input.close() }
        let count = try decodedUInt32(readExactly(4, from: input))
        var plaintext = Data()

        for _ in 0..<count {
            try Task.checkCancellation()
            let length = try decodedUInt32(readExactly(4, from: input))
            guard length > 0 else { throw SecurityError.invalidBlob }
            let sealed = try readExactly(Int(length), from: input)
            plaintext.append(try decrypt(sealed, using: key))
        }
        guard (try input.read(upToCount: 1) ?? Data()).isEmpty else {
            throw SecurityError.invalidBlob
        }
        return plaintext
    }

    func decryptLargeFile(at sourceURL: URL, to destinationURL: URL, using key: SymmetricKey) throws {
        let input = try FileHandle(forReadingFrom: sourceURL)
        defer { try? input.close() }
        let count = try decodedUInt32(readExactly(4, from: input))

        FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
        let output = try FileHandle(forWritingTo: destinationURL)
        do {
            for _ in 0..<count {
                try Task.checkCancellation()
                let length = try decodedUInt32(readExactly(4, from: input))
                guard length > 0 else { throw SecurityError.invalidBlob }
                let sealed = try readExactly(Int(length), from: input)
                try output.write(contentsOf: try decrypt(sealed, using: key))
            }
            guard (try input.read(upToCount: 1) ?? Data()).isEmpty else {
                throw SecurityError.invalidBlob
            }
            try output.synchronize()
            try output.close()
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: destinationURL.path
            )
        } catch {
            try? output.close()
            try? FileManager.default.removeItem(at: destinationURL)
            throw error
        }
    }

    private func encodedUInt32(_ value: UInt32) -> Data {
        var bigEndian = value.bigEndian
        return withUnsafeBytes(of: &bigEndian) { Data($0) }
    }

    private func decodedUInt32(_ data: Data) throws -> UInt32 {
        guard data.count == 4 else { throw SecurityError.invalidBlob }
        return data.reduce(UInt32.zero) { ($0 << 8) | UInt32($1) }
    }

    private func readExactly(_ count: Int, from handle: FileHandle) throws -> Data {
        guard count >= 0 else { throw SecurityError.invalidBlob }
        var plaintext = Data()
        while plaintext.count < count {
            let next = try handle.read(upToCount: count - plaintext.count) ?? Data()
            guard !next.isEmpty else { throw SecurityError.invalidBlob }
            plaintext.append(next)
        }
        return plaintext
    }
}
