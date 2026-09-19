import SwiftUI
import UIKit

/// Drives one vault transfer from pairing through to verified completion.
///
/// Holds the state machine so the views stay declarative. Invalid moves are
/// impossible by construction: every transition goes through a method here,
/// and the transfer itself only starts once the user has confirmed the
/// verification code.
@MainActor
@Observable
final class VaultTransferCoordinator {
    enum Role: Sendable {
        /// The old iPhone, which holds the vault.
        case sender
        /// The new iPhone, which will receive it.
        case receiver
    }

    enum Phase: Equatable {
        case idle
        /// Receiver is advertising and showing its code; sender is scanning.
        case pairing
        /// Both devices are connected and showing a code to compare.
        case awaitingConfirmation(String)
        case transferring
        case verifying
        case finished(biometricsWereEnabled: Bool)
        case cancelled
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var role: Role?
    /// Encoded into the QR shown by the receiving device.
    private(set) var pairingPayload: PairingPayload?

    let status = CloudBackupStatus()

    private var transferTask: Task<Void, Never>?
    private var confirmation: CheckedContinuation<Void, Error>?
    private var startedAt: Date?

    var throughputBytesPerSecond: Double {
        guard let startedAt, status.bytesDone > 0 else { return 0 }
        let elapsed = Date().timeIntervalSince(startedAt)
        guard elapsed > 1 else { return 0 }
        return Double(status.bytesDone) / elapsed
    }

    var isBusy: Bool {
        switch phase {
        case .pairing, .awaitingConfirmation, .transferring, .verifying: true
        case .idle, .finished, .cancelled, .failed: false
        }
    }

    // MARK: - Starting

    /// New iPhone: advertise, show the code, and wait to be contacted.
    func startReceiving(session: AppSession) {
        guard transferTask == nil else { return }
        role = .receiver
        do {
            let payload = try PairingPayload.generate()
            pairingPayload = payload
            phase = .pairing
            run(session: session) { [status] in
                let provider = PSKTransportProvider(role: .listener, payload: payload)
                return try await provider.withTransport { transport, verification in
                    try await self.confirm(verification)
                    let receiver = TransferReceiver(
                        transport: transport,
                        pathsByKind: [
                            .primary: VaultPaths(kind: .primary),
                            .decoy: VaultPaths(kind: .decoy)
                        ],
                        status: status
                    )
                    return try await receiver.receive()
                }
            }
        } catch {
            phase = .failed(message(for: error))
        }
    }

    /// Old iPhone: connect using the scanned code and stream the vaults.
    func startSending(scanned payload: PairingPayload, session: AppSession) {
        guard transferTask == nil else { return }
        role = .sender
        phase = .pairing

        var paths: [VaultKind: VaultPaths] = [.primary: VaultPaths(kind: .primary)]
        // The decoy travels too, so a migration doesn't silently lose it.
        if session.decoyConfigured { paths[.decoy] = VaultPaths(kind: .decoy) }
        let sendPaths = paths

        run(session: session) { [status] in
            let provider = PSKTransportProvider(role: .connector, payload: payload)
            return try await provider.withTransport { transport, verification in
                try await self.confirm(verification)
                let sender = TransferSender(
                    transport: transport,
                    pathsByKind: sendPaths,
                    status: status
                )
                try await sender.send()
                return false
            }
        }
    }

    // MARK: - User gates

    /// Called when the user confirms the codes match on both iPhones.
    func confirmCodesMatch() {
        guard case .awaitingConfirmation = phase else { return }
        let pending = confirmation
        confirmation = nil
        phase = .transferring
        startedAt = Date()
        pending?.resume()
    }

    func reportCodesDoNotMatch() {
        let pending = confirmation
        confirmation = nil
        pending?.resume(throwing: SecurityError.pairingFailed(
            String(localized: "The codes didn’t match, so the transfer was stopped.")
        ))
    }

    func cancel() {
        guard isBusy else { return }
        let pending = confirmation
        confirmation = nil
        // Flip the phase first so Stop can dismiss immediately. The running
        // task is then cancelled; it must not overwrite this with `.failed`.
        phase = .cancelled
        pending?.resume(throwing: SecurityError.transferCancelled)
        transferTask?.cancel()
    }

    func reset() {
        transferTask?.cancel()
        transferTask = nil
        confirmation = nil
        pairingPayload = nil
        role = nil
        startedAt = nil
        phase = .idle
    }

    // MARK: - Private

    /// Suspends until the user has compared the codes on both devices.
    ///
    /// The pre-shared key already rules out a man in the middle; this catches
    /// the user pairing with the wrong iPhone.
    private func confirm(_ verification: PeerVerification) async throws {
        switch verification {
        case .handledBySystem:
            // Wi-Fi Aware already showed a system PIN and had it entered.
            phase = .transferring
            startedAt = Date()
        case .sixDigitCode(let code):
            phase = .awaitingConfirmation(code)
            try await withCheckedThrowingContinuation { continuation in
                confirmation = continuation
            }
        }
    }

    private func run(
        session: AppSession,
        _ work: @escaping @Sendable () async throws -> Bool
    ) {
        // A multi-gigabyte transfer outlasts the auto-lock timer, and the
        // vault locking mid-stream would pull the files out from under it.
        session.beginSystemInteraction()
        UIApplication.shared.isIdleTimerDisabled = true

        transferTask = Task { [weak self] in
            defer {
                session.endSystemInteraction()
                UIApplication.shared.isIdleTimerDisabled = false
            }
            do {
                let biometricsWereEnabled = try await work()
                guard let self, self.phase != .cancelled else { return }
                self.phase = .finished(biometricsWereEnabled: biometricsWereEnabled)
            } catch {
                self?.applyTerminalFailure(error)
            }
            self?.transferTask = nil
        }
    }

    private func applyTerminalFailure(_ error: Error) {
        if case .cancelled = phase { return }
        if error is CancellationError {
            phase = .cancelled
            return
        }
        if case SecurityError.transferCancelled = error {
            phase = .cancelled
            return
        }
        phase = .failed(message(for: error))
    }

    private func message(for error: Error) -> String {
        if case SecurityError.transferCancelled = error {
            return SecurityError.transferCancelled.errorDescription ?? ""
        }
        return (error as? SecurityError)?.errorDescription ?? error.localizedDescription
    }
}
