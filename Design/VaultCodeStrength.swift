import Foundation
import SwiftUI

/// A rough guessability estimate for a vault code, used to nudge people away
/// from short numeric codes now that letters and symbols are accepted.
///
/// The estimate assumes a randomly chosen code over the character classes
/// actually used, which flatters human-chosen codes. It is guidance for the
/// person typing, not a security guarantee, and nothing in the app gates on
/// it beyond the 8-character minimum.
struct VaultCodeStrength: Sendable, Equatable {
    enum Level: Sendable, Equatable {
        case weak
        case fair
        case strong
    }

    let level: Level
    let estimatedBits: Int

    static func evaluate(_ code: String) -> VaultCodeStrength {
        guard !code.isEmpty else {
            return VaultCodeStrength(level: .weak, estimatedBits: 0)
        }

        var alphabet = 0
        if code.rangeOfCharacter(from: .decimalDigits) != nil { alphabet += 10 }
        if code.rangeOfCharacter(from: .lowercaseLetters) != nil { alphabet += 26 }
        if code.rangeOfCharacter(from: .uppercaseLetters) != nil { alphabet += 26 }
        let symbols = CharacterSet.alphanumerics.inverted
        if code.rangeOfCharacter(from: symbols) != nil { alphabet += 32 }

        let bits = Int(Double(code.count) * log2(Double(max(alphabet, 2))))
        let level: Level = switch bits {
        case ..<40: .weak
        case 40..<70: .fair
        default: .strong
        }
        return VaultCodeStrength(level: level, estimatedBits: bits)
    }

    var fraction: Double {
        // Cap the bar at the threshold for "strong" so it fills predictably.
        min(Double(estimatedBits) / 70.0, 1.0)
    }

    var label: String {
        switch level {
        case .weak: String(localized: "Weak")
        case .fair: String(localized: "Okay")
        case .strong: String(localized: "Strong")
        }
    }

    /// A concrete next step, or `nil` once the code is strong.
    var guidance: String? {
        switch level {
        case .weak, .fair:
            String(localized: "Longer codes that mix letters, numbers, and symbols are harder to guess.")
        case .strong:
            nil
        }
    }

    var tint: Color {
        switch level {
        case .weak: .red
        case .fair: .orange
        case .strong: .green
        }
    }
}
