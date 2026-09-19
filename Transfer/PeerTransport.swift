import Foundation

/// A duplex byte channel between two devices, already authenticated and
/// encrypted by the time a caller sees it.
///
/// Two conformances exist: `WiFiAwareTransport` (iOS 26+, QUIC over
/// system-paired Wi-Fi Aware) and `PSKTransport` (iOS 17+, TLS-PSK over
/// peer-to-peer Wi-Fi, bootstrapped by a QR code). Everything above this
/// protocol — framing, the wire protocol, the manifest, the sender and
/// receiver — is written once and is transport-agnostic.
protocol PeerTransport: Sendable {
    /// Writes bytes and returns once the peer has accepted them, which is what
    /// gives the sender back-pressure on a multi-gigabyte stream.
    func send(_ data: Data) async throws

    /// Reads exactly `count` bytes, or throws if the peer closes first.
    func receive(exactly count: Int) async throws -> Data

    func close() async
}

/// How a pair of devices established trust, surfaced so the UI can explain
/// what the user should be checking.
enum PeerVerification: Sendable, Equatable {
    /// Wi-Fi Aware pairing. The system already showed and checked a PIN, so
    /// the app has nothing further to confirm.
    case handledBySystem
    /// TLS-PSK. The app derives this from the session and both devices must
    /// display the same value for the user to compare.
    case sixDigitCode(String)
}

/// Establishes a channel and keeps it alive for the duration of one transfer.
///
/// Scoped rather than long-lived because the iOS 26 Network API only vends a
/// `NetworkConnection` inside a closure. Expressing both transports this way
/// keeps a single abstraction instead of one shape per generation.
protocol PeerTransportProvider: Sendable {
    /// `@escaping` because `NetworkListener.run` stores its handler.
    func withTransport<T: Sendable>(
        _ body: @escaping @Sendable (any PeerTransport, PeerVerification) async throws -> T
    ) async throws -> T
}

/// Carries a result out of a scoped `run` handler that can only return Void.
final class TransferResultBox<T: Sendable>: @unchecked Sendable {
    private var value: T?
    private let lock = NSLock()

    func set(_ newValue: T) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func take() throws -> T {
        lock.lock()
        let result = value
        lock.unlock()
        guard let result else {
            throw SecurityError.transferFailed(
                String(localized: "The transfer ended before it finished.")
            )
        }
        return result
    }
}
