import SwiftUI

/// Live progress for a backup, restore, or device transfer.
struct BackupProgressRow: View {
    let status: CloudBackupStatus

    @Environment(\.calcTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                if status.isWaitingToShowProgress {
                    ProgressView()
                        .tint(theme.vaultAccent)
                }

                if showsDeterminateBar {
                    ProgressView(value: status.fractionComplete)
                        .tint(theme.vaultAccent)
                        .frame(maxWidth: .infinity)
                    Text(status.percentComplete)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(theme.primaryText)
                        .layoutPriority(1)
                        .accessibilityHidden(true)
                }
            }

            Text(headline)
                .font(.callout)
                .foregroundStyle(theme.primaryText)

            if let remaining = status.remainingDescription {
                Text(remaining)
                    .font(.footnote)
                    .foregroundStyle(theme.vaultSecondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phaseLabel)
        .accessibilityValue(accessibilityValue)
        // Progress changes constantly; announcing every tick would make
        // VoiceOver unusable.
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var showsDeterminateBar: Bool {
        (status.phase == .transferring && status.bytesTotal > 0)
            || status.phase == .verifying
            || status.phase == .finished
    }

    private var accessibilityValue: String {
        if status.isWaitingToShowProgress, !showsDeterminateBar {
            return headline
        }
        if let remaining = status.remainingDescription {
            return "\(status.percentComplete), \(headline), \(remaining)"
        }
        return "\(status.percentComplete), \(headline)"
    }

    private var phaseLabel: String {
        switch status.phase {
        case .preparing: String(localized: "Preparing")
        case .transferring: String(localized: "Transferring")
        case .verifying: String(localized: "Checking")
        case .finished: String(localized: "Finished")
        case .failed: String(localized: "Failed")
        case .idle: String(localized: "Idle")
        }
    }

    private var headline: String {
        switch status.phase {
        case .preparing:
            return String(localized: "Preparing…")
        case .transferring where status.filesTotal == 0 && status.bytesTotal == 0:
            return String(localized: "Starting…")
        case .transferring, .verifying, .finished, .failed, .idle:
            let bytes = "\(formatted(status.bytesDone)) of \(formatted(status.bytesTotal))"
            guard status.filesTotal > 0 else { return bytes }
            return "\(status.filesDone) of \(status.filesTotal) files · \(bytes)"
        }
    }

    private func formatted(_ bytes: Int64) -> String {
        ByteCountFormatStyle(style: .file).format(bytes)
    }
}
