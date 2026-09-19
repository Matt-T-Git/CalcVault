import SwiftUI

/// Decorative loop: two devices and a 6-digit match code.
struct VaultIntroTransferScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 232.0
    @State private var codeVisible = false

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 28) {
                deviceGlyph
                Image(systemName: "arrow.forward")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(theme.vaultSecondary)
                    .opacity(codeVisible ? 1 : 0.35)
                deviceGlyph
            }

            Text("482193")
                .font(.title.monospacedDigit().weight(.semibold))
                .foregroundStyle(theme.primaryText)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(theme.vaultCard)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(theme.hairline, lineWidth: 1)
                }
                .scaleEffect(codeVisible ? 1 : 0.86)
                .opacity(codeVisible ? 1 : 0)
        }
        .frame(height: heroSize)
        .accessibilityHidden(true)
        .task(id: "\(isActive)-\(reduceMotion)") {
            await play()
        }
    }

    private var deviceGlyph: some View {
        Image(systemName: CurrentDevice.symbolName)
            .font(.largeTitle.weight(.semibold))
            .foregroundStyle(theme.vaultAccent)
            .frame(width: heroSize * 0.28, height: heroSize * 0.28)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(theme.vaultCard)
            )
    }

    @MainActor
    private func play() async {
        showFinishedFrame()
        guard isActive, !reduceMotion else { return }

        while !Task.isCancelled {
            reset()
            try? await Task.sleep(for: .milliseconds(280))
            if Task.isCancelled { return }

            withAnimation(CalcTheme.tourSpring) {
                codeVisible = true
            }
            try? await Task.sleep(for: .milliseconds(1700))
            if Task.isCancelled { return }
        }
    }

    private func reset() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            codeVisible = false
        }
    }

    private func showFinishedFrame() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            codeVisible = true
        }
    }
}
