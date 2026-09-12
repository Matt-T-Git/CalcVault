import Foundation
import CryptoKit
import CommonCrypto

enum PasswordKDF {
    static let iterationCount: UInt32 = 600_000
    static let saltLength = 16
    static let derivedKeyLength = 32

    static func randomSalt() -> Data {
        var bytes = [UInt8](repeating: 0, count: saltLength)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(status == errSecSuccess)
        return Data(bytes)
    }

    /// PBKDF2-HMAC-SHA256 (≥600,000 iterations) then domain-separated HKDF.
    /// `@concurrent` keeps this CPU-heavy operation off the caller's actor.
    @concurrent
    static func deriveKEK(password: String, salt: Data) async throws -> SymmetricKey {
        guard !password.isEmpty, salt.count >= saltLength else {
            throw SecurityError.keyDerivationFailed
        }

        try Task.checkCancellation()
        var passwordBytes = Array(password.utf8)
        defer { _ = passwordBytes.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) } }
        var derivedBytes = [UInt8](repeating: 0, count: derivedKeyLength)
        defer { _ = derivedBytes.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) } }

        let result: Int32 = passwordBytes.withUnsafeBufferPointer { passwordBuffer in
            salt.withUnsafeBytes { saltBuffer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBuffer.baseAddress,
                    passwordBuffer.count,
                    saltBuffer.bindMemory(to: UInt8.self).baseAddress,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    iterationCount,
                    &derivedBytes,
                    derivedBytes.count
                )
            }
        }

        guard result == kCCSuccess else {
            throw SecurityError.keyDerivationFailed
        }
        try Task.checkCancellation()

        let intermediate = SymmetricKey(data: Data(derivedBytes))

        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: intermediate,
            salt: Data("Calc.KEK.v1".utf8),
            info: Data("vault-master-wrap".utf8),
            outputByteCount: 32
        )
    }
}
