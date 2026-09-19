import SwiftUI

/// Live progress for a backup, restore, or device transfer.
///
/// Reports measured counts rather than a spinner, because these operations
/// can run for tens of minutes and a user needs to see that it is moving.
struct BackupProgressRow: View {
    let status: CloudBackupStatus
    var throughputBytesPerSecond: Double = 0

    @Environment(\.calcTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: status.fractionComplete)
                .tint(theme.vaultAccent)

            Text(headline)
                .font(.callout)
                .foregroundStyle(theme.primaryText)

            if let remaining = status.remainingDescription(
                throughputBytesPerSecond: throughputBytesPerSecond
            ) {
                Text(remaining)
                    .font(.footnote)
                    .foregroundStyle(theme.vaultSecondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phaseLabel)
        .accessibilityValue(headline)
        // Progress changes constantly; announcing every tick would make
        // VoiceOver unusable.
        .accessibilityAddTraits(.updatesFrequently)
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
        let bytes = "\(formatted(status.bytesDone)) of \(formatted(status.bytesTotal))"
        guard status.filesTotal > 0 else { return bytes }
        return "\(status.filesDone) of \(status.filesTotal) files · \(bytes)"
    }

    private func formatted(_ bytes: Int64) -> String {
        ByteCountFormatStyle(style: .file).format(bytes)
    }
}
