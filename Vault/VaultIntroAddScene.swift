import SwiftUI

/// Decorative loop: four media chips leave the plus and land on a grid.
struct VaultIntroAddScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 232.0
    @State private var landedCount = 0
    @State private var plusScale: CGFloat = 1

    private let chips: [(symbol: String, dx: CGFloat, dy: CGFloat)] = [
        ("photo", -1, -1),
        ("video", 1, -1),
        ("waveform", -1, 1),
        ("doc", 1, 1)
    ]

    var body: some View {
        ZStack {
            Circle()
                .fill(theme.vaultAccent.opacity(0.14))
                .frame(width: heroSize * 0.42, height: heroSize * 0.42)

            ForEach(Array(chips.enumerated()), id: \.offset) { index, chip in
                chipView(symbol: chip.symbol, landed: landedCount > index)
                    .offset(landedOffset(dx: chip.dx, dy: chip.dy, landed: landedCount > index))
            }

            Image(systemName: "plus")
                .font(.title.weight(.bold))
                .foregroundStyle(theme.accentForeground)
                .frame(width: heroSize * 0.22, height: heroSize * 0.22)
                .background(Circle().fill(theme.vaultAccent))
                .scaleEffect(plusScale)
        }
        .frame(height: heroSize)
        .accessibilityHidden(true)
        .task(id: "\(isActive)-\(reduceMotion)") {
            await play()
        }
    }

    private func chipView(symbol: String, landed: Bool) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(theme.primaryText)
            .frame(width: heroSize * 0.2, height: heroSize * 0.2)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(theme.vaultCard)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(theme.hairline, lineWidth: 1)
            }
            .scaleEffect(landed ? 1 : 0.35)
            .opacity(landed ? 1 : 0)
    }

    private func landedOffset(dx: CGFloat, dy: CGFloat, landed: Bool) -> CGSize {
        let travel = heroSize * 0.28
        return CGSize(
            width: landed ? dx * travel : 0,
            height: landed ? dy * travel : 0
        )
    }

    @MainActor
    private func play() async {
        showFinishedFrame()
        guard isActive, !reduceMotion else { return }

        while !Task.isCancelled {
            reset()
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }

            withAnimation(CalcTheme.tourSpring) {
                plusScale = 1.12
            }
            try? await Task.sleep(for: .milliseconds(160))
            if Task.isCancelled { return }

            for count in 1...chips.count {
                withAnimation(CalcTheme.tourSpring) {
                    landedCount = count
                    plusScale = count == chips.count ? 1.18 : 1
                }
                try? await Task.sleep(for: .milliseconds(240))
                if Task.isCancelled { return }
            }

            withAnimation(CalcTheme.tourSoftSpring) {
                plusScale = 1
            }
            try? await Task.sleep(for: .milliseconds(1800))
            if Task.isCancelled { return }
        }
    }

    private func reset() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            landedCount = 0
            plusScale = 1
        }
    }

    private func showFinishedFrame() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            landedCount = chips.count
            plusScale = 1
        }
    }
}
