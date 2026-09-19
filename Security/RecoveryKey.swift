import Foundation
import CryptoKit

/// A 128-bit secret that protects the cloud copy of a vault master key.
///
/// The vault code cannot do this job. Codes are user-chosen and often eight
/// digits, which a copy of `wrap.dat` in iCloud would expose to an offline
/// dictionary attack at PBKDF2 speed. A recovery key is full-entropy, so the
/// uploaded envelope is not guessable at any budget.
///
/// Generated once, shown once, never written to disk, never logged. If the
/// user loses it the backup is unrecoverable, which is the intended property.
struct RecoveryKey: Sendable, Equatable {
    /// 128 bits.
    static let byteCount = 16
    /// 128 bits at 5 bits per character, rounded up.
    static let characterCount = 26
    private static let groupSize = 5

    /// Crockford base32: no I, L, O or U, so it survives handwriting and
    /// reading aloud. Decoding folds the confusable characters back in.
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// Held as a `SymmetricKey` rather than `Data` so CryptoKit zeroes the
    /// buffer when this value goes away.
    private let material: SymmetricKey

    private init(material: SymmetricKey) {
        self.material = material
    }

    static func generate() throws -> RecoveryKey {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        defer { bytes.resetBytes() }
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw SecurityError.keyDerivationFailed
        }
        return RecoveryKey(material: SymmetricKey(data: Data(bytes)))
    }

    /// Parses user input. Tolerant of case, spacing, dashes, and the
    /// characters Crockford treats as confusable.
    init(userInput: String) throws {
        var buffer = 0
        var bitCount = 0
        var bytes: [UInt8] = []
        var characters = 0

        for character in userInput.uppercased() {
            guard !character.isWhitespace, character != "-" else { continue }
            guard let value = Self.decodeValue(character) else {
                throw SecurityError.invalidRecoveryKey
            }
            characters += 1
            buffer = (buffer << 5) | value
            bitCount += 5
            if bitCount >= 8 {
                bytes.append(UInt8((buffer >> (bitCount - 8)) & 0xFF))
                bitCount -= 8
            }
        }

        guard characters == Self.characterCount, bytes.count == Self.byteCount else {
            throw SecurityError.invalidRecoveryKey
        }
        defer { bytes.resetBytes() }
        self.material = SymmetricKey(data: Data(bytes))
    }

    /// Grouped for transcription. The trailing group is one character longer
    /// because 26 does not divide evenly by five.
    var formatted: String {
        let raw = Self.encode(material)
        var groups: [String] = []
        var index = raw.startIndex
        let wholeGroups = (Self.characterCount / Self.groupSize) - 1

        for _ in 0..<wholeGroups {
            let end = raw.index(index, offsetBy: Self.groupSize)
            groups.append(String(raw[index..<end]))
            index = end
        }
        groups.append(String(raw[index...]))
        return groups.joined(separator: "-")
    }

    /// Domain-separated key-encryption key for the cloud envelope.
    ///
    /// HKDF rather than PBKDF2: the input is already full-entropy, so key
    /// stretching would only cost time without adding security.
    func derivedKEK() -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: material,
            salt: Data("Calc.RKK.v1".utf8),
            info: Data("vault-master-wrap-recovery".utf8),
            outputByteCount: 32
        )
    }

    func wrap(_ vaultMasterKey: SymmetricKey, using crypto: CryptoEngine) async throws -> Data {
        try await crypto.wrapKey(vaultMasterKey, using: derivedKEK())
    }

    /// Opens a cloud envelope.
    ///
    /// Remaps the failure to `.invalidRecoveryKey`, because `CryptoEngine`
    /// reports every unwrap failure as a wrong vault code and that would be
    /// a misleading thing to show here.
    func unwrap(_ wrapped: Data, using crypto: CryptoEngine) async throws -> SymmetricKey {
        do {
            return try await crypto.unwrapKey(wrapped, using: derivedKEK())
        } catch {
            throw SecurityError.invalidRecoveryKey
        }
    }

    // MARK: - Crockford base32

    private static func encode(_ key: SymmetricKey) -> String {
        key.withUnsafeBytes { raw in
            var output = ""
            output.reserveCapacity(characterCount)
            var buffer = 0
            var bitCount = 0

            for byte in raw {
                buffer = (buffer << 8) | Int(byte)
                bitCount += 8
                while bitCount >= 5 {
                    output.append(alphabet[(buffer >> (bitCount - 5)) & 0x1F])
                    bitCount -= 5
                }
            }
            if bitCount > 0 {
                output.append(alphabet[(buffer << (5 - bitCount)) & 0x1F])
            }
            return output
        }
    }

    private static func decodeValue(_ character: Character) -> Int? {
        switch character {
        // Crockford folds these onto digits so a misread never blocks recovery.
        case "I", "L": 1
        case "O": 0
        default: alphabet.firstIndex(of: character)
        }
    }
}

extension RecoveryKey: CustomStringConvertible, CustomDebugStringConvertible {
    /// Deliberately opaque so a stray interpolation cannot leak the key into
    /// a log line or a crash report.
    var description: String { "RecoveryKey(redacted)" }
    var debugDescription: String { description }
}

private extension [UInt8] {
    /// Best-effort scrub of a temporary key buffer.
    mutating func resetBytes() {
        withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) }
    }
}
