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
    static func deriveKEK(password: String, salt: Data) throws -> SymmetricKey {
        guard !password.isEmpty, salt.count >= saltLength else {
            throw SecurityError.keyDerivationFailed
        }

        var derivedBytes = [UInt8](repeating: 0, count: derivedKeyLength)

        let result: Int32 = password.withCString { passwordPtr in
            salt.withUnsafeBytes { saltBuffer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordPtr,
                    password.utf8.count,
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

        let intermediate = SymmetricKey(data: Data(derivedBytes))
        for i in derivedBytes.indices { derivedBytes[i] = 0 }

        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: intermediate,
            salt: Data("Calc.KEK.v1".utf8),
            info: Data("vault-master-wrap".utf8),
            outputByteCount: 32
        )
    }
}
