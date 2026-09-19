import Foundation
import Security

/// What the QR code carries on the fallback transfer path.
///
/// The pre-shared key in here *is* the authentication. Only a device that has
/// seen the code on the other device's screen can complete the TLS handshake,
/// so a machine sitting on the same peer-to-peer Wi-Fi link cannot interpose
/// itself. That is also why the payload is generated fresh for every attempt
/// and discarded afterwards.
struct PairingPayload: Codable, Sendable, Equatable {
    /// Matches `NSBonjourServices` and `WiFiAwareServices` in Info.plist.
    static let bonjourType = "_calcvault._tcp"
    static let currentVersion = 1

    /// 256 bits. Large enough that capturing the handshake and grinding the
    /// key offline is not a threat.
    static let keyByteCount = 32

    var version: Int
    /// Bonjour instance name the receiving device advertises under.
    var serviceName: String
    var preSharedKey: Data
    var pskIdentity: Data

    static func generate() throws -> PairingPayload {
        PairingPayload(
            version: currentVersion,
            serviceName: "calc-\(UUID().uuidString.prefix(8).lowercased())",
            preSharedKey: try randomBytes(keyByteCount),
            pskIdentity: try randomBytes(16)
        )
    }

    private static func randomBytes(_ count: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else {
            throw SecurityError.pairingFailed(
                String(localized: "Couldn’t start a secure pairing session.")
            )
        }
        defer { bytes.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) } }
        return Data(bytes)
    }

    /// Compact JSON for the QR code. Roughly 120 bytes, which fits a
    /// low-density symbol that scans quickly at arm's length.
    func encodedForQRCode() throws -> Data {
        try JSONEncoder().encode(self)
    }

    static func decode(fromQRCode data: Data) throws -> PairingPayload {
        let payload: PairingPayload
        do {
            payload = try JSONDecoder().decode(PairingPayload.self, from: data)
        } catch {
            throw SecurityError.pairingFailed(
                String(localized: "That code isn’t a Calc transfer code.")
            )
        }
        guard payload.version == currentVersion else {
            throw SecurityError.incompatibleTransferVersion
        }
        guard payload.preSharedKey.count == keyByteCount else {
            throw SecurityError.pairingFailed(
                String(localized: "That transfer code is damaged. Try scanning again.")
            )
        }
        return payload
    }
}

extension PairingPayload: CustomStringConvertible {
    /// Contains a live pre-shared key, so it must never print.
    var description: String { "PairingPayload(redacted)" }
}
