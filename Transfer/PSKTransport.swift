import Foundation
import Network
import Security

/// TLS-PSK over peer-to-peer Wi-Fi, bootstrapped by the QR code.
///
/// This is the fallback path, used whenever either device predates Wi-Fi
/// Aware (iOS 26 and iPhone 12). TN3213 notes TLS-PSK "doesn't work with
/// QUIC, it doesn't support TLS 1.3, and it only works with the older Network
/// framework API", which is why this uses `NWListener`/`NWConnection` and
/// tops out at TLS 1.2.
///
/// That ceiling is acceptable here because everything sent is already
/// AES-256-GCM ciphertext plus a code-wrapped key. Breaking the transport
/// yields files nobody can open.
actor PSKTransport: PeerTransport {
    private let connection: NWConnection
    private let listener: NWListener?
    private var buffer = Data()
    private var isClosed = false

    let verification: PeerVerification

    private init(connection: NWConnection, listener: NWListener?, verification: PeerVerification) {
        self.connection = connection
        self.listener = listener
        self.verification = verification
    }

    // MARK: - Establishing

    /// Receiving device: advertise and wait for the sender to connect.
    static func listen(with payload: PairingPayload) async throws -> PSKTransport {
        let parameters = makeParameters(for: payload)
        let listener = try NWListener(using: parameters)
        listener.service = NWListener.Service(
            name: payload.serviceName,
            type: PairingPayload.bonjourType
        )

        let connection: NWConnection = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<NWConnection, Error>) in
                let box = ContinuationBox(continuation)
                listener.newConnectionHandler = { connection in
                    // One transfer, one connection. Anything further is noise.
                    listener.newConnectionHandler = nil
                    box.resume(returning: connection)
                }
                listener.stateUpdateHandler = { state in
                    if case .failed(let error) = state {
                        box.resume(throwing: SecurityError.pairingFailed(error.localizedDescription))
                    }
                }
                listener.start(queue: .global(qos: .userInitiated))
            }
        } onCancel: {
            listener.cancel()
        }

        try await start(connection)
        return PSKTransport(
            connection: connection,
            listener: listener,
            verification: .sixDigitCode(try verificationCode(for: connection))
        )
    }

    /// Sending device: find the advertised service and connect to it.
    static func connect(using payload: PairingPayload) async throws -> PSKTransport {
        let parameters = makeParameters(for: payload)
        let endpoint = NWEndpoint.service(
            name: payload.serviceName,
            type: PairingPayload.bonjourType,
            domain: "local",
            interface: nil
        )
        let connection = NWConnection(to: endpoint, using: parameters)
        try await start(connection)
        return PSKTransport(
            connection: connection,
            listener: nil,
            verification: .sixDigitCode(try verificationCode(for: connection))
        )
    }

    private static func makeParameters(for payload: PairingPayload) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let security = tls.securityProtocolOptions

        let key = payload.preSharedKey.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = payload.pskIdentity.withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(
            security,
            key as dispatch_data_t,
            identity as dispatch_data_t
        )
        sec_protocol_options_append_tls_ciphersuite(
            security,
            tls_ciphersuite_t(rawValue: TLS_PSK_WITH_AES_128_GCM_SHA256)!
        )

        let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        // Apple peer-to-peer Wi-Fi. Off by default, and without it the two
        // devices need a shared network, which defeats the point.
        parameters.includePeerToPeer = true
        return parameters
    }

    private static func start(_ connection: NWConnection) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, Error>) in
                let box = ContinuationBox(continuation)
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        box.resume(returning: ())
                    case .failed(let error):
                        box.resume(throwing: SecurityError.pairingFailed(error.localizedDescription))
                    case .cancelled:
                        box.resume(throwing: SecurityError.transferCancelled)
                    default:
                        break
                    }
                }
                connection.start(queue: .global(qos: .userInitiated))
            }
        } onCancel: {
            connection.cancel()
        }
    }

    // MARK: - Verification code

    /// Derives a short code both devices can display, using the TLS keying
    /// material exporter from RFC 5705.
    ///
    /// The pre-shared key already prevents a man in the middle. This exists
    /// so the user can catch the other mistake: scanning the wrong phone.
    private static func verificationCode(for connection: NWConnection) throws -> String {
        guard
            let metadata = connection.metadata(definition: NWProtocolTLS.definition)
                as? NWProtocolTLS.Metadata
        else {
            throw SecurityError.pairingFailed(
                String(localized: "Couldn’t confirm the secure connection.")
            )
        }

        let label = "calc-vault-transfer-sas-v1"
        let exported: DispatchData? = label.withCString { pointer in
            sec_protocol_metadata_create_secret(
                metadata.securityProtocolMetadata,
                strlen(pointer),
                pointer,
                4
            ) as? DispatchData
        }

        guard let exported, exported.count == 4 else {
            throw SecurityError.pairingFailed(
                String(localized: "Couldn’t confirm the secure connection.")
            )
        }

        var bytes = [UInt8](repeating: 0, count: 4)
        bytes.withUnsafeMutableBytes { exported.copyBytes(to: $0, count: 4) }
        let value = bytes.reduce(UInt32.zero) { ($0 << 8) | UInt32($1) }
        return String(format: "%06u", value % 1_000_000)
    }

    // MARK: - PeerTransport

    func send(_ data: Data) async throws {
        guard !isClosed else { throw SecurityError.peerDisconnected }
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let box = ContinuationBox(continuation)
                // Completion-gated so the caller cannot outrun the link and pile
                // a multi-gigabyte vault into memory.
                connection.send(
                    content: data,
                    completion: .contentProcessed { error in
                        if let error {
                            box.resume(throwing: SecurityError.transferFailed(error.localizedDescription))
                        } else {
                            box.resume(returning: ())
                        }
                    }
                )
            }
        } onCancel: {
            connection.cancel()
        }
    }

    /// Network framework allocates a buffer of `maximumLength` before the
    /// read. Passing a multi-gigabyte count (a desynced frame header, or a
    /// whole-file length) will crash the receiving device.
    private static let socketReadByteSize = 16 * 1024

    func receive(exactly count: Int) async throws -> Data {
        guard count >= 0, count <= TransferFraming.maximumFrameByteSize else {
            throw TransferFraming.oversizedFrameError
        }
        while buffer.count < count {
            guard !isClosed else { throw SecurityError.peerDisconnected }
            let want = min(count - buffer.count, Self.socketReadByteSize)
            let chunk = try await receiveSome(upTo: max(want, 1))
            guard !chunk.isEmpty else { throw SecurityError.peerDisconnected }
            // If Network.framework ignores `maximumLength` and hands back a
            // huge TLS buffer, drop it immediately — do not append.
            guard chunk.count <= Self.socketReadByteSize * 4 else {
                throw TransferFraming.oversizedFrameError
            }
            buffer.append(chunk)
            guard buffer.count <= TransferFraming.maximumFrameByteSize else {
                throw TransferFraming.oversizedFrameError
            }
        }
        let result = Data(buffer.prefix(count))
        if count >= buffer.count {
            buffer = Data()
        } else {
            buffer = Data(buffer.dropFirst(count))
        }
        return result
    }

    private func receiveSome(upTo count: Int) async throws -> Data {
        try Task.checkCancellation()
        let maximumLength = min(count, Self.socketReadByteSize)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Data, Error>) in
                let box = ContinuationBox(continuation)
                connection.receive(minimumIncompleteLength: 1, maximumLength: maximumLength) {
                    content, _, isComplete, error in
                    if let error {
                        box.resume(throwing: SecurityError.transferFailed(error.localizedDescription))
                    } else if let content, !content.isEmpty {
                        box.resume(returning: content)
                    } else if isComplete {
                        box.resume(throwing: SecurityError.peerDisconnected)
                    } else {
                        box.resume(returning: Data())
                    }
                }
            }
        } onCancel: {
            connection.cancel()
        }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        connection.cancel()
        listener?.cancel()
    }
}

/// Scoped wrapper so the QR path presents the same shape as Wi-Fi Aware.
struct PSKTransportProvider: PeerTransportProvider {
    enum Role: Sendable {
        /// Receiving device: advertises and waits.
        case listener
        /// Sending device: scanned the code and dials out.
        case connector
    }

    let role: Role
    let payload: PairingPayload

    func withTransport<T: Sendable>(
        _ body: @escaping @Sendable (any PeerTransport, PeerVerification) async throws -> T
    ) async throws -> T {
        let transport = switch role {
        case .listener: try await PSKTransport.listen(with: payload)
        case .connector: try await PSKTransport.connect(using: payload)
        }

        // `verification` is an immutable Sendable `let`, so it is nonisolated
        // and reading it does not hop onto the actor.
        let verification = transport.verification
        do {
            let result = try await body(transport, verification)
            await transport.close()
            return result
        } catch {
            await transport.close()
            throw error
        }
    }
}

/// Guards a continuation against the double-resume that Network framework
/// callbacks invite: a connection can report `.failed` after `.ready`, and
/// resuming twice traps.
private final class ContinuationBox<T>: @unchecked Sendable {
    private var continuation: CheckedContinuation<T, Error>?
    private let lock = NSLock()

    init(_ continuation: CheckedContinuation<T, Error>) {
        self.continuation = continuation
    }

    func resume(returning value: sending T) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }

    func resume(throwing error: Error) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(throwing: error)
    }
}
