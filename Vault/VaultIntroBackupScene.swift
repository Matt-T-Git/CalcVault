import SwiftUI

/// Decorative loop: encrypted iCloud backup tiles appear in sequence.
struct VaultIntroBackupScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 232.0
    @State private var visibleCount = 0

    private let tiles = ["lock.icloud", "key.fill", "arrow.down.icloud"]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(tiles.enumerated()), id: \.offset) { index, symbol in
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(theme.vaultAccent)
                    .frame(width: heroSize * 0.26, height: heroSize * 0.26)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(theme.vaultCard)
                    )
                    .scaleEffect(visibleCount > index ? 1 : 0.7)
                    .opacity(visibleCount > index ? 1 : 0)
            }
        }
        .frame(height: heroSize)
        .accessibilityHidden(true)
        .task(id: "\(isActive)-\(reduceMotion)") {
            await play()
        }
    }

    @MainActor
    private func play() async {
        showFinishedFrame()
        guard isActive, !reduceMotion else { return }

        while !Task.isCancelled {
            reset()
            try? await Task.sleep(for: .milliseconds(160))
            if Task.isCancelled { return }

            for count in 1...tiles.count {
                withAnimation(CalcTheme.tourSpring) {
                    visibleCount = count
                }
                try? await Task.sleep(for: .milliseconds(260))
                if Task.isCancelled { return }
            }
            try? await Task.sleep(for: .milliseconds(1700))
        }
    }

    private func reset() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            visibleCount = 0
        }
    }

    private func showFinishedFrame() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            visibleCount = tiles.count
        }
    }
}
