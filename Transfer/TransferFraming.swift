import Foundation

/// Length-prefixed framing over a byte stream.
///
/// TCP and QUIC streams carry bytes, not messages, so boundaries have to be
/// explicit. Every frame is a four-byte big-endian length followed by that
/// many bytes, matching the `UInt32` encoding `CryptoEngine` already uses for
/// its chunked blob container.
enum TransferFraming {
    static let headerByteCount = 4

    /// Control messages (JSON) must fit in memory. File bytes are streamed
    /// and may use a larger on-wire length without assembling the frame.
    static let maximumFrameByteSize = 8 * 1024 * 1024

    /// How many file bytes to pull from the socket at once.
    static let streamReadByteSize = 16 * 1024

    /// Flush dirty pages this often so jetsam does not charge the process
    /// for a whole video sitting in the write cache.
    static let syncEveryByteSize = 8 * 1024 * 1024

    static let progressPublishByteSize = 512 * 1024

    /// Bytes the sender may have in flight before it must wait. Without this
    /// the iPad's Network.framework receive buffer grows until jetsam
    /// (1850 MB on the device that died).
    static let flowControlWindowByteSize = 1024 * 1024

    static var oversizedFrameError: SecurityError {
        .transferFailed(
            String(localized: "The transfer was interrupted. Start again from the beginning.")
        )
    }

    static func header(forPayloadCount count: Int) throws -> Data {
        guard count >= 0, count <= maximumFrameByteSize else {
            throw oversizedFrameError
        }
        var bigEndian = UInt32(count).bigEndian
        return withUnsafeBytes(of: &bigEndian) { Data($0) }
    }

    /// Parsed length with no cap. File chunks use this so a whole-file frame
    /// can be streamed instead of allocated.
    static func length(fromHeader header: Data) throws -> Int {
        guard header.count == headerByteCount else {
            throw SecurityError.transferFailed("Truncated frame header.")
        }
        return Int(header.reduce(UInt32.zero) { ($0 << 8) | UInt32($1) })
    }

    static func payloadCount(fromHeader header: Data) throws -> Int {
        let count = try length(fromHeader: header)
        guard count <= maximumFrameByteSize else {
            throw oversizedFrameError
        }
        return count
    }

    static func frame(_ payload: Data) throws -> Data {
        try header(forPayloadCount: payload.count) + payload
    }
}

extension PeerTransport {
    func send(frame payload: Data) async throws {
        try await send(TransferFraming.frame(payload))
    }

    func receiveFrame() async throws -> Data {
        let header = try await receive(exactly: TransferFraming.headerByteCount)
        let count = try TransferFraming.payloadCount(fromHeader: header)
        guard count > 0 else { return Data() }
        return try await receive(exactly: count)
    }
}
