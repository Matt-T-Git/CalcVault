import SwiftUI

/// The full transfer flow for either side of the pair.
///
/// Both roles share a screen because the steps line up: pair, compare a
/// code, watch progress, finish. Only the pairing step differs — one iPhone
/// shows the code, the other scans it.
struct VaultTransferView: View {
    let role: VaultTransferCoordinator.Role
    let onClose: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @State private var coordinator = VaultTransferCoordinator()
    @State private var scanError: String?
    @AccessibilityFocusState private var focusedElement: Element?

    private enum Element: Hashable { case title }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.vaultBackground.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        content
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .navigationTitle(role == .sender ? "Transfer Vault" : "Transfer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(coordinator.isBusy ? "Stop" : "Close") {
                        coordinator.cancel()
                        if !coordinator.isBusy { onClose() }
                    }
                }
            }
        }
        // Leaving mid-transfer would drop the connection and waste the run.
        .interactiveDismissDisabled(coordinator.isBusy)
        .onAppear {
            if role == .receiver { coordinator.startReceiving(session: session) }
        }
        .onDisappear { coordinator.reset() }
    }

    @ViewBuilder
    private var content: some View {
        switch coordinator.phase {
        case .idle:
            senderIntro
        case .pairing:
            role == .receiver ? AnyView(receiverPairing) : AnyView(senderScanning)
        case .awaitingConfirmation(let code):
            verification(code: code)
        case .transferring, .verifying:
            progress
        case .finished(let biometricsWereEnabled):
            finished(biometricsWereEnabled: biometricsWereEnabled)
        case .cancelled:
            outcome(
                title: "Transfer stopped",
                body: "Nothing was changed on either iPhone."
            )
        case .failed(let message):
            outcome(title: "Transfer didn’t finish", body: LocalizedStringKey(message))
        }
    }

    // MARK: - Steps

    private var senderIntro: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading(
                "Move your vault",
                "Everything stays encrypted and goes straight to your other iPhone. Nothing is uploaded."
            )
            bullet("wifi", "Both iPhones need to be nearby. No Wi-Fi network or internet needed.")
            bullet("lock.shield", "Your code is never sent. You’ll use the same one on the new iPhone.")
            bullet("iphone", "This iPhone keeps everything. Nothing here is deleted.")

            if let scanError {
                Text(scanError)
                    .font(.footnote)
                    .foregroundStyle(.red.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }

            primaryButton("Scan the New iPhone") {
                coordinator.reset()
                scanError = nil
                startScanning = true
            }
        }
        .sheet(isPresented: $startScanning) {
            scannerSheet
        }
    }

    @State private var startScanning = false

    private var scannerSheet: some View {
        NavigationStack {
            QRScannerView(
                onScanned: { data in
                    startScanning = false
                    do {
                        let payload = try PairingPayload.decode(fromQRCode: data)
                        coordinator.startSending(scanned: payload, session: session)
                    } catch {
                        scanError = (error as? SecurityError)?.errorDescription
                            ?? error.localizedDescription
                    }
                },
                onFailure: { error in
                    startScanning = false
                    scanError = (error as? SecurityError)?.errorDescription
                        ?? error.localizedDescription
                }
            )
            .ignoresSafeArea()
            .navigationTitle("Scan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { startScanning = false }
                }
            }
        }
    }

    private var receiverPairing: some View {
        VStack(alignment: .leading, spacing: 20) {
            heading(
                "Scan this on your old iPhone",
                "Open Calc on your old iPhone, unlock Memory, then choose Transfer to New iPhone."
            )

            if let payload = coordinator.pairingPayload,
               let encoded = try? payload.encodedForQRCode() {
                QRCodeImage(payload: encoded)
                    .frame(maxWidth: .infinity)
            }

            HStack(spacing: 10) {
                ProgressView()
                Text("Waiting for your old iPhone…")
                    .font(.callout)
                    .foregroundStyle(theme.vaultSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var senderScanning: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text("Connecting…")
                .foregroundStyle(theme.vaultSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func verification(code: String) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            heading(
                "Check the code",
                "Make sure this matches the code on your other iPhone."
            )

            Text(spaced(code))
                .font(.system(size: 42, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.primaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(theme.vaultCard)
                )
                .accessibilityLabel("Verification code")
                .accessibilityValue(spaced(code))

            primaryButton("Codes Match") {
                coordinator.confirmCodesMatch()
            }

            Button("They’re different") {
                coordinator.reportCodesDoNotMatch()
            }
            .font(.callout)
            .foregroundStyle(.red.opacity(0.9))
            .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading(
                "Moving your vault",
                "Keep both iPhones nearby and Calc open."
            )
            BackupProgressRow(
                status: coordinator.status,
                throughputBytesPerSecond: coordinator.throughputBytesPerSecond
            )
        }
    }

    private func finished(biometricsWereEnabled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            heading(
                "Vault transferred",
                role == .sender
                    ? "Everything arrived and was checked. This iPhone still has your vault — delete it yourself when you’re ready."
                    : "Everything arrived and was checked. Unlock Memory with the same code you used before."
            )
            if role == .receiver, biometricsWereEnabled {
                bullet("faceid", "Face ID doesn’t transfer between iPhones. You can turn it back on in Settings.")
            }
            primaryButton("Done", action: onClose)
        }
    }

    private func outcome(title: LocalizedStringKey, body: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            heading(title, body)
            primaryButton("Close", action: onClose)
        }
    }

    // MARK: - Pieces

    private func heading(_ title: LocalizedStringKey, _ body: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundStyle(theme.primaryText)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focusedElement, equals: .title)
            Text(body)
                .font(.body)
                .foregroundStyle(theme.vaultSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func bullet(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label {
            Text(text)
                .font(.callout)
                .foregroundStyle(theme.vaultSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(theme.vaultAccent)
        }
        .labelStyle(.titleAndIcon)
    }

    private func primaryButton(
        _ title: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Capsule().fill(theme.vaultAccent))
                .foregroundStyle(theme.accentForeground)
        }
        .padding(.top, 8)
    }

    /// VoiceOver reads "482913" as a single number; spacing makes it digits.
    private func spaced(_ code: String) -> String {
        code.map(String.init).joined(separator: " ")
    }
}
