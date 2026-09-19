import Foundation

/// Length-prefixed framing over a byte stream.
///
/// TCP and QUIC streams carry bytes, not messages, so boundaries have to be
/// explicit. Every frame is a four-byte big-endian length followed by that
/// many bytes, matching the `UInt32` encoding `CryptoEngine` already uses for
/// its chunked blob container.
enum TransferFraming {
    static let headerByteCount = 4

    /// A peer claiming a frame larger than this is malfunctioning or hostile;
    /// either way the allocation must not be attempted.
    static let maximumFrameByteSize = 8 * 1024 * 1024

    static func header(forPayloadCount count: Int) throws -> Data {
        guard count >= 0, count <= maximumFrameByteSize else {
            throw SecurityError.transferFailed("Frame too large to send.")
        }
        var bigEndian = UInt32(count).bigEndian
        return withUnsafeBytes(of: &bigEndian) { Data($0) }
    }

    static func payloadCount(fromHeader header: Data) throws -> Int {
        guard header.count == headerByteCount else {
            throw SecurityError.transferFailed("Truncated frame header.")
        }
        let value = header.reduce(UInt32.zero) { ($0 << 8) | UInt32($1) }
        let count = Int(value)
        guard count <= maximumFrameByteSize else {
            throw SecurityError.transferFailed("Frame exceeds the size limit.")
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
