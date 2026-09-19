import Foundation
import Network

#if canImport(WiFiAware)
import WiFiAware
#endif

/// Wi-Fi Aware transport, used whenever both iPhones support it.
///
/// Preferred over the QR path because pairing is handled by the system:
/// `DeviceDiscoveryUI` shows a six-digit PIN on one device and asks for it on
/// the other, using the Wi-Fi Alliance pairing exchange. That is a
/// standardised, OS-implemented authentication, so the app neither generates
/// a pre-shared key nor derives its own verification code. It also gets
/// TLS 1.3, which TLS-PSK cannot offer.
///
/// Requires iOS 26 and iPhone 12 or later on *both* devices, which is why the
/// QR path still exists: on a migration the older device is usually the
/// source.
@available(iOS 26.0, *)
enum WiFiAwareService {
    /// Must match the `WiFiAwareServices` key in Info.plist exactly; an
    /// unknown name traps at runtime rather than failing gracefully.
    static let name = PairingPayload.bonjourType

    static var publishable: WAPublishableService? {
        WAPublishableService.allServices[name]
    }

    static var subscribable: WASubscribableService? {
        WASubscribableService.allServices[name]
    }

    /// Wi-Fi Aware needs hardware support as well as the OS version.
    static var isSupported: Bool {
        publishable != nil && subscribable != nil
    }
}

/// Adapts the iOS 26 `NetworkConnection` to `PeerTransport`.
///
/// `receive(exactly:)` is native here, so unlike the TLS-PSK path there is no
/// re-buffering to do.
@available(iOS 26.0, *)
final class NetworkConnectionTransport<Stack: StreamProtocol>: PeerTransport, @unchecked Sendable {
    private let connection: NetworkConnection<Stack>

    init(connection: NetworkConnection<Stack>) {
        self.connection = connection
    }

    func send(_ data: Data) async throws {
        try await connection.send(data)
    }

    func receive(exactly count: Int) async throws -> Data {
        guard count >= 0, count <= TransferFraming.maximumFrameByteSize else {
            throw TransferFraming.oversizedFrameError
        }
        let message = try await connection.receive(exactly: count)
        return message.content
    }

    func close() async {
        // The enclosing `run` scope owns the connection's lifetime.
    }
}

/// Publishes the service and waits for the paired device to connect.
@available(iOS 26.0, *)
struct WiFiAwarePublisherProvider: PeerTransportProvider {
    func withTransport<T: Sendable>(
        _ body: @escaping @Sendable (any PeerTransport, PeerVerification) async throws -> T
    ) async throws -> T {
        guard let service = WiFiAwareService.publishable else {
            throw SecurityError.pairingFailed(
                String(localized: "This \(CurrentDevice.name) doesn’t support Wi-Fi Aware transfers.")
            )
        }

        let listener = try NetworkListener(
            for: .wifiAware(.connecting(to: service, from: .allPairedDevices))
        ) {
            TLS { TCP() }
        }

        let box = TransferResultBox<T>()
        try await listener.run { connection in
            let transport = NetworkConnectionTransport(connection: connection)
            // Pairing already proved identity, so there is no code to compare.
            box.set(try await body(transport, .handledBySystem))
        }
        return try box.take()
    }
}

/// Connects to a device the user picked in the system pairing UI.
@available(iOS 26.0, *)
struct WiFiAwareSubscriberProvider: PeerTransportProvider {
    let endpoint: NWEndpoint

    func withTransport<T: Sendable>(
        _ body: @escaping @Sendable (any PeerTransport, PeerVerification) async throws -> T
    ) async throws -> T {
        let box = TransferResultBox<T>()
        try await withNetworkConnection(to: endpoint) {
            TLS { TCP() }
        } _: { connection in
            let transport = NetworkConnectionTransport(connection: connection)
            box.set(try await body(transport, .handledBySystem))
        }
        return try box.take()
    }
}
