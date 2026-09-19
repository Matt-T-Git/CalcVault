import CryptoKit
import XCTest
@testable import Calc

/// Codes became alphanumeric, so the key derivation path has to hold for
/// anything a standard keyboard can produce — and existing numeric codes must
/// keep deriving exactly the same key.
final class VaultCodeTests: XCTestCase {
    private var root: URL!
    private var paths: VaultPaths!
    private var session: VaultCryptoSession!
    private var keychain: KeychainStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        paths = VaultPaths(kind: .primary, baseURL: root)
        keychain = KeychainStore(service: "com.filesafe.calc.tests.\(UUID().uuidString)")
        session = VaultCryptoSession(kind: .primary, paths: paths, rateLimitPaths: paths, keychain: keychain)
    }

    override func tearDown() async throws {
        try? await keychain.wipeAll()
        try? FileManager.default.removeItem(at: root)
    }

    private func setUpThenUnlock(with code: String) async throws {
        _ = try await session.setup(password: code, enableBiometrics: false)
        await session.lock()
        try await session.unlock(password: code, recordFailure: false)
        let isUnlocked = await session.isUnlocked
        XCTAssertTrue(isUnlocked, "Should unlock with \(code.count) characters")
    }

    func testNumericCodeStillWorks() async throws {
        try await setUpThenUnlock(with: "83719204")
    }

    func testMixedCaseAlphanumericCode() async throws {
        try await setUpThenUnlock(with: "Hunter2abcDEF")
    }

    func testCodeWithSpacesAndPunctuation() async throws {
        try await setUpThenUnlock(with: "correct horse battery!")
    }

    /// `PasswordKDF` hashes `Array(password.utf8)`, so multi-byte scalars must
    /// survive the round trip intact.
    func testCodeWithNonASCIICharacters() async throws {
        try await setUpThenUnlock(with: "pässwörd–ünïcode🔐")
    }

    func testCaseIsSignificant() async throws {
        _ = try await session.setup(password: "Hunter2abc", enableBiometrics: false)
        await session.lock()
        let matches = try await session.passwordMatches("hunter2abc")
        XCTAssertFalse(matches, "A code differing only in case must not unlock")
    }

    func testShortCodeIsStillRejected() async throws {
        do {
            _ = try await session.setup(password: "abc", enableBiometrics: false)
            XCTFail("Expected a short code to be rejected")
        } catch let error as SecurityError {
            guard case .passwordTooShort = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    /// Restore writes brand new key material because the old `wrap.dat` is
    /// never uploaded.
    func testAdoptingRestoredKeyRewrapsUnderTheNewCode() async throws {
        let crypto = CryptoEngine()
        let restoredKey = await crypto.generateVaultMasterKey()

        try await session.adoptRestoredVaultMasterKey(restoredKey, newPassword: "newCode12345")
        await session.lock()
        try await session.unlock(password: "newCode12345", recordFailure: false)

        let recovered = try await session.currentVMK()
        XCTAssertEqual(recovered, restoredKey)
    }

    func testDerivingMasterKeyDoesNotUnlockTheSession() async throws {
        _ = try await session.setup(password: "decoyCode123", enableBiometrics: false)
        await session.lock()

        let key = try await session.vaultMasterKey(forPassword: "decoyCode123")
        let isUnlocked = await session.isUnlocked
        XCTAssertFalse(isUnlocked, "Reading the key must not leave the vault open")
        XCTAssertEqual(key.bitCount, 256)
    }
}

final class VaultCodeStrengthTests: XCTestCase {
    /// The case that motivated allowing letters: eight digits is roughly 26
    /// bits, which is not enough to protect a cloud artefact.
    func testEightDigitCodeReadsAsWeak() {
        XCTAssertEqual(VaultCodeStrength.evaluate("12345678").level, .weak)
    }

    func testLongerNumericCodeImproves() {
        let short = VaultCodeStrength.evaluate("12345678")
        let long = VaultCodeStrength.evaluate("1234567890123456")
        XCTAssertGreaterThan(long.estimatedBits, short.estimatedBits)
    }

    func testMixedAlphanumericReachesStrong() {
        XCTAssertEqual(VaultCodeStrength.evaluate("Tr0ub4dor&Horse3").level, .strong)
    }

    func testEmptyCodeIsWeakAndDoesNotCrash() {
        let strength = VaultCodeStrength.evaluate("")
        XCTAssertEqual(strength.level, .weak)
        XCTAssertEqual(strength.estimatedBits, 0)
        XCTAssertEqual(strength.fraction, 0)
    }

    func testFractionIsClamped() {
        let strength = VaultCodeStrength.evaluate(String(repeating: "aA1!", count: 20))
        XCTAssertLessThanOrEqual(strength.fraction, 1.0)
    }

    func testGuidanceDisappearsOnlyWhenStrong() {
        XCTAssertEqual(
            VaultCodeStrength.evaluate("12345678").guidance,
            "Longer codes that mix letters, numbers, and symbols are harder to guess."
        )
        XCTAssertNil(VaultCodeStrength.evaluate("Tr0ub4dor&Horse3").guidance)
    }
}

final class PairingPayloadTests: XCTestCase {
    func testPayloadRoundTripsThroughQRCoding() throws {
        let payload = try PairingPayload.generate()
        let decoded = try PairingPayload.decode(fromQRCode: payload.encodedForQRCode())
        XCTAssertEqual(decoded, payload)
    }

    func testGeneratesFullEntropyKeys() throws {
        let first = try PairingPayload.generate()
        let second = try PairingPayload.generate()

        XCTAssertEqual(first.preSharedKey.count, PairingPayload.keyByteCount)
        XCTAssertNotEqual(first.preSharedKey, second.preSharedKey)
        XCTAssertNotEqual(first.serviceName, second.serviceName)
    }

    /// The QR is scanned as UTF-8 text, so the encoding has to survive that.
    func testEncodingIsValidUTF8() throws {
        let payload = try PairingPayload.generate()
        let encoded = try payload.encodedForQRCode()
        let text = try XCTUnwrap(String(data: encoded, encoding: .utf8))
        let reparsed = try PairingPayload.decode(
            fromQRCode: try XCTUnwrap(text.data(using: .utf8))
        )
        XCTAssertEqual(reparsed, payload)
    }

    func testRejectsForeignAndDamagedCodes() {
        XCTAssertThrowsError(try PairingPayload.decode(fromQRCode: Data("https://example.com".utf8)))
        XCTAssertThrowsError(try PairingPayload.decode(fromQRCode: Data()))
    }

    func testRejectsMismatchedProtocolVersion() throws {
        let payload = try PairingPayload.generate()
        var json = try JSONSerialization.jsonObject(
            with: payload.encodedForQRCode()
        ) as! [String: Any]
        json["version"] = PairingPayload.currentVersion + 1
        let bumped = try JSONSerialization.data(withJSONObject: json)

        XCTAssertThrowsError(try PairingPayload.decode(fromQRCode: bumped)) { error in
            guard case SecurityError.incompatibleTransferVersion = error else {
                return XCTFail("Expected a version mismatch, got \(error)")
            }
        }
    }

    /// The payload carries a live pre-shared key and must not print.
    func testDescriptionIsRedacted() throws {
        let payload = try PairingPayload.generate()
        XCTAssertEqual("\(payload)", "PairingPayload(redacted)")
    }
}
