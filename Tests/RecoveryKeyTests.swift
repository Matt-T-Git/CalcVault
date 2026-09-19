import XCTest
import CryptoKit
@testable import Calc

final class RecoveryKeyTests: XCTestCase {
    func testFormattedKeyRoundTrips() throws {
        for _ in 0..<200 {
            let key = try RecoveryKey.generate()
            let restored = try RecoveryKey(userInput: key.formatted)
            XCTAssertEqual(key, restored)
        }
    }

    func testFormattedKeyShape() throws {
        let key = try RecoveryKey.generate()
        let groups = key.formatted.split(separator: "-").map(String.init)

        XCTAssertEqual(groups.count, 5)
        XCTAssertEqual(groups.joined().count, RecoveryKey.characterCount)
        let allowed = CharacterSet(charactersIn: "0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        XCTAssertTrue(
            groups.joined().unicodeScalars.allSatisfy(allowed.contains),
            "Recovery keys must stay inside the Crockford alphabet"
        )
    }

    func testParsingToleratesUserFormatting() throws {
        let key = try RecoveryKey.generate()
        let canonical = key.formatted

        let messy = [
            canonical.lowercased(),
            canonical.replacingOccurrences(of: "-", with: ""),
            canonical.replacingOccurrences(of: "-", with: " "),
            "  \(canonical)  "
        ]
        for variant in messy {
            XCTAssertEqual(try RecoveryKey(userInput: variant), key, "Failed for \(variant)")
        }
    }

    /// Crockford folds the characters people misread. A key containing `1` or
    /// `0` must still parse when someone types `I`, `L` or `O`.
    func testConfusableCharactersFoldToDigits() throws {
        let key = try RecoveryKey.generate()
        let canonical = key.formatted

        let withConfusables = canonical
            .replacingOccurrences(of: "1", with: "I")
            .replacingOccurrences(of: "0", with: "O")
        XCTAssertEqual(try RecoveryKey(userInput: withConfusables), key)
    }

    func testRejectsWrongLengthAndBadCharacters() {
        XCTAssertThrowsError(try RecoveryKey(userInput: ""))
        XCTAssertThrowsError(try RecoveryKey(userInput: "ABCDE-FGHJK"))
        XCTAssertThrowsError(try RecoveryKey(userInput: String(repeating: "A", count: 27)))
        // U is excluded from the Crockford alphabet.
        XCTAssertThrowsError(try RecoveryKey(userInput: String(repeating: "U", count: 26)))
    }

    func testDistinctKeysDeriveDistinctKEKs() throws {
        let first = try RecoveryKey.generate()
        let second = try RecoveryKey.generate()
        XCTAssertNotEqual(first, second)
        XCTAssertNotEqual(first.derivedKEK(), second.derivedKEK())
    }

    func testWrapAndUnwrapRestoresVaultMasterKey() async throws {
        let crypto = CryptoEngine()
        let vmk = await crypto.generateVaultMasterKey()
        let key = try RecoveryKey.generate()

        let envelope = try await key.wrap(vmk, using: crypto)
        let restored = try await key.unwrap(envelope, using: crypto)
        XCTAssertEqual(restored, vmk)
    }

    func testWrongRecoveryKeyIsReportedAsSuch() async throws {
        let crypto = CryptoEngine()
        let vmk = await crypto.generateVaultMasterKey()
        let envelope = try await RecoveryKey.generate().wrap(vmk, using: crypto)
        let wrongKey = try RecoveryKey.generate()

        do {
            _ = try await wrongKey.unwrap(envelope, using: crypto)
            XCTFail("Expected the wrong recovery key to be rejected")
        } catch let error as SecurityError {
            guard case .invalidRecoveryKey = error else {
                return XCTFail("Expected .invalidRecoveryKey, got \(error)")
            }
        }
    }

    /// The key must never be interpolated into a log line or crash report.
    func testDescriptionIsRedacted() throws {
        let key = try RecoveryKey.generate()
        XCTAssertFalse("\(key)".contains(key.formatted.prefix(5)))
        XCTAssertEqual("\(key)", "RecoveryKey(redacted)")
    }
}
