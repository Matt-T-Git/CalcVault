import Foundation
import Security

/// Builds a password with `SecRandomCopyBytes`. Nothing is copied to the pasteboard here.
enum PasswordGenerator {
    static let minimumLength = 12
    static let maximumLength = 64
    static let defaultLength = 20

    struct Options: Equatable, Sendable {
        var length: Int = PasswordGenerator.defaultLength
        var includesUppercase = true
        var includesLowercase = true
        var includesNumbers = true
        var includesSymbols = true

        var isValid: Bool {
            (minimumLength...maximumLength).contains(length) && hasSelection
        }

        var hasSelection: Bool {
            includesUppercase || includesLowercase || includesNumbers || includesSymbols
        }

        fileprivate var pools: [String] {
            var sets: [String] = []
            if includesUppercase { sets.append("ABCDEFGHJKLMNPQRSTUVWXYZ") }
            if includesLowercase { sets.append("abcdefghijkmnopqrstuvwxyz") }
            if includesNumbers { sets.append("23456789") }
            if includesSymbols { sets.append("!@#$%^&*_-+=?") }
            return sets
        }
    }

    static func generate(_ options: Options) throws -> String {
        let pools = options.pools
        guard options.isValid, !pools.isEmpty else { throw SecurityError.passwordOptionsEmpty }
        let length = options.length
        var characters: [Character] = []
        characters.reserveCapacity(length)
        for pool in pools {
            characters.append(try randomCharacter(in: pool))
        }
        let combined = pools.joined()
        while characters.count < length {
            characters.append(try randomCharacter(in: combined))
        }
        return String(try shuffled(characters))
    }

    private static func randomCharacter(in pool: String) throws -> Character {
        let characters = Array(pool)
        let index = try randomIndex(upperBound: characters.count)
        return characters[index]
    }

    private static func shuffled(_ characters: [Character]) throws -> [Character] {
        var result = characters
        guard result.count > 1 else { return result }
        for index in stride(from: result.count - 1, through: 1, by: -1) {
            let swap = try randomIndex(upperBound: index + 1)
            result.swapAt(index, swap)
        }
        return result
    }

    private static func randomIndex(upperBound: Int) throws -> Int {
        guard upperBound > 1 else { return 0 }
        var value: UInt32 = 0
        let status = SecRandomCopyBytes(kSecRandomDefault, MemoryLayout<UInt32>.size, &value)
        guard status == errSecSuccess else { throw SecurityError.encryptionFailed }
        return Int(value % UInt32(upperBound))
    }
}
