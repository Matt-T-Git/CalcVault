import Foundation

/// Messages exchanged during a vault transfer.
///
/// Versioned from the first release: two iPhones on different app versions
/// must refuse to transfer rather than corrupt a vault trying.
///
/// Control messages are JSON for readability and forward compatibility; file
/// chunks are raw bytes behind a one-byte tag, so a gigabyte of payload never
/// pays for base64.
enum TransferMessage: Sendable {
    case start(Start)
    case vaultKeyMaterial(VaultKeyMaterial)
    case fileStart(FileStart)
    case fileChunk(Data)
    case fileComplete(FileComplete)
    case transferComplete(TransferComplete)
    case acknowledge(Acknowledge)
    case cancel(Cancel)

    /// v2 adds mid-file window acknowledgements so the sender cannot fill
    /// the receiver's Network.framework buffer up to the jetsam limit.
    static let protocolVersion = 2

    // MARK: - Payloads

    struct Start: Codable, Sendable {
        var protocolVersion: Int
        var manifest: VaultArchiveManifest
        var vaultKinds: [VaultKind]
    }

    /// The code-wrapped master key, copied verbatim.
    ///
    /// This is why no raw key ever crosses the wire: the receiver gets the
    /// same sealed blob the sender had, and it stays useless until the user
    /// types the code they already know.
    struct VaultKeyMaterial: Codable, Sendable {
        var vaultKind: VaultKind
        var wrapData: Data
        var saltData: Data
        /// Whether the source had biometric unlock on. The keychain item
        /// itself is device-bound and cannot travel, so this is only a hint
        /// to offer re-enrolment after the first unlock.
        var biometricsWereEnabled: Bool
    }

    struct FileStart: Codable, Sendable {
        var entry: VaultArchiveEntry
    }

    struct FileComplete: Codable, Sendable {
        var entryID: String
        var sha256: String
    }

    struct TransferComplete: Codable, Sendable {
        var manifestDigest: String
        var fileCount: Int
        var totalByteSize: Int64
    }

    struct Acknowledge: Codable, Sendable {
        enum Stage: String, Codable, Sendable {
            case ready
            /// Receiver has written the current flow-control window to disk.
            case window
            case fileStored
            case verified
        }
        var stage: Stage
        var entryID: String?
    }

    struct Cancel: Codable, Sendable {
        var reason: String
    }

    // MARK: - Coding

    private enum Tag: UInt8 {
        case start = 1
        case vaultKeyMaterial = 2
        case fileStart = 3
        case fileChunk = 4
        case fileComplete = 5
        case transferComplete = 6
        case acknowledge = 7
        case cancel = 8
    }

    static func isFileChunk(tag: UInt8) -> Bool {
        tag == Tag.fileChunk.rawValue
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        switch self {
        case .start(let value): return try tagged(.start, encoder.encode(value))
        case .vaultKeyMaterial(let value): return try tagged(.vaultKeyMaterial, encoder.encode(value))
        case .fileStart(let value): return try tagged(.fileStart, encoder.encode(value))
        case .fileChunk(let data): return tagged(.fileChunk, data)
        case .fileComplete(let value): return try tagged(.fileComplete, encoder.encode(value))
        case .transferComplete(let value): return try tagged(.transferComplete, encoder.encode(value))
        case .acknowledge(let value): return try tagged(.acknowledge, encoder.encode(value))
        case .cancel(let value): return try tagged(.cancel, encoder.encode(value))
        }
    }

    static func decoded(from frame: Data) throws -> TransferMessage {
        guard let first = frame.first, let tag = Tag(rawValue: first) else {
            throw SecurityError.transferFailed(String(localized: "Unrecognised message from the other device."))
        }
        let body = frame.dropFirst()
        let decoder = JSONDecoder()

        do {
            switch tag {
            case .start:
                return .start(try decoder.decode(Start.self, from: body))
            case .vaultKeyMaterial:
                return .vaultKeyMaterial(try decoder.decode(VaultKeyMaterial.self, from: body))
            case .fileStart:
                return .fileStart(try decoder.decode(FileStart.self, from: body))
            case .fileChunk:
                return .fileChunk(Data(body))
            case .fileComplete:
                return .fileComplete(try decoder.decode(FileComplete.self, from: body))
            case .transferComplete:
                return .transferComplete(try decoder.decode(TransferComplete.self, from: body))
            case .acknowledge:
                return .acknowledge(try decoder.decode(Acknowledge.self, from: body))
            case .cancel:
                return .cancel(try decoder.decode(Cancel.self, from: body))
            }
        } catch is DecodingError {
            throw SecurityError.transferFailed(String(localized: "Damaged message from the other device."))
        }
    }

    private func tagged(_ tag: Tag, _ body: Data) -> Data {
        var data = Data([tag.rawValue])
        data.append(body)
        return data
    }
}
