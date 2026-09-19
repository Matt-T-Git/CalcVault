import Foundation

/// Observable progress for the backup and restore screens.
@MainActor
@Observable
final class CloudBackupStatus {
    enum Phase: Sendable, Equatable {
        case idle
        case preparing
        case transferring
        case verifying
        case finished
        case failed(String)

        var isActive: Bool {
            switch self {
            case .preparing, .transferring, .verifying: true
            case .idle, .finished, .failed: false
            }
        }
    }

    /// True while work is happening but no measured bytes have landed yet.
    /// The progress row shows a spinner here instead of a frozen 0%.
    var isWaitingToShowProgress: Bool {
        switch phase {
        case .preparing:
            true
        case .transferring:
            filesDone == 0 && bytesDone == 0
        case .idle, .verifying, .finished, .failed:
            false
        }
    }

    var phase: Phase = .idle {
        didSet {
            if phase == .transferring {
                markTransferStarted()
            }
        }
    }
    var filesDone = 0
    var filesTotal = 0
    var bytesDone: Int64 = 0
    var bytesTotal: Int64 = 0
    var lastCompletedAt: Date?
    /// Set when the transfer phase starts so remaining time can use a
    /// measured bytes-per-second instead of a guess.
    private var transferStartedAt: Date?

    var fractionComplete: Double {
        switch phase {
        case .verifying, .finished:
            return 1
        case .idle, .preparing, .transferring, .failed:
            guard bytesTotal > 0 else { return 0 }
            return min(Double(bytesDone) / Double(bytesTotal), 1)
        }
    }

    var percentComplete: String {
        fractionComplete.formatted(.percent.precision(.fractionLength(0)))
    }

    var throughputBytesPerSecond: Double {
        guard let transferStartedAt, bytesDone > 0 else { return 0 }
        let elapsed = Date().timeIntervalSince(transferStartedAt)
        guard elapsed > 1 else { return 0 }
        return Double(bytesDone) / elapsed
    }

    /// Deliberately coarse. A precise-looking countdown that keeps changing
    /// reads as broken, so this rounds hard and says "about".
    var remainingDescription: String? {
        remainingDescription(throughputBytesPerSecond: throughputBytesPerSecond)
    }

    func remainingDescription(throughputBytesPerSecond: Double) -> String? {
        guard phase == .transferring, throughputBytesPerSecond > 0 else { return nil }
        let remaining = Double(bytesTotal - bytesDone)
        guard remaining > 0 else { return nil }

        let seconds = remaining / throughputBytesPerSecond
        if seconds < 90 {
            return String(localized: "About a minute remaining")
        }
        // Rounding 90s upward means `minutes` is never 1 here.
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 {
            return String(localized: "About \(minutes) minutes remaining")
        }
        let hours = Int((Double(minutes) / 60).rounded())
        if hours == 1 {
            return String(localized: "About an hour remaining")
        }
        return String(localized: "About \(hours) hours remaining")
    }

    func reset(filesTotal: Int, bytesTotal: Int64) {
        phase = .preparing
        self.filesTotal = filesTotal
        self.bytesTotal = bytesTotal
        filesDone = 0
        bytesDone = 0
        transferStartedAt = nil
    }

    func markTransferStarted(at date: Date = Date()) {
        if transferStartedAt == nil {
            transferStartedAt = date
        }
    }

    func recordProgress(files: Int, bytes: Int64) {
        if phase == .transferring {
            markTransferStarted()
        }
        filesDone += files
        bytesDone += bytes
    }
}
