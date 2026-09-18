import SwiftUI

/// Decorative loop: a vault grid recedes and the calculator mark settles over it.
struct VaultIntroLockScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 232.0
    @State private var showingCalculator = false
    @State private var keysIn = false

    var body: some View {
        ZStack {
            vaultGrid
                .scaleEffect(showingCalculator ? 0.55 : 1)
                .opacity(showingCalculator ? 0 : 1)

            calculatorMark
                .scaleEffect(showingCalculator ? 1 : 0.78)
                .opacity(showingCalculator ? 1 : 0)
        }
        .frame(height: heroSize)
        .accessibilityHidden(true)
        .task(id: "\(isActive)-\(reduceMotion)") {
            await play()
        }
    }

    private var vaultGrid: some View {
        let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(0..<9, id: \.self) { index in
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(index == 4 ? theme.vaultAccent.opacity(0.45) : theme.vaultCard)
                    .overlay {
                        if index == 4 {
                            Image(systemName: "lock.fill")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(theme.accentForeground)
                        }
                    }
                    .aspectRatio(1, contentMode: .fit)
            }
        }
        .padding(16)
        .frame(width: heroSize * 0.72, height: heroSize * 0.72)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(theme.vaultCard.opacity(0.55))
        )
    }

    private var calculatorMark: some View {
        let keySize = heroSize * 0.13
        return VStack(spacing: heroSize * 0.045) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.displayBackground)
                .frame(height: heroSize * 0.11)
                .overlay(alignment: .trailing) {
                    Image(systemName: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.displayText)
                        .padding(.trailing, 10)
                }

            VStack(spacing: heroSize * 0.045) {
                HStack(spacing: heroSize * 0.045) {
                    calcKey("plus", size: keySize, accent: false, index: 0)
                    calcKey("minus", size: keySize, accent: false, index: 1)
                }
                HStack(spacing: heroSize * 0.045) {
                    calcKey("multiply", size: keySize, accent: false, index: 2)
                    calcKey("divide", size: keySize, accent: true, index: 3)
                }
            }
        }
        .padding(heroSize * 0.07)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(theme.keypadBackground)
        )
        .padding(heroSize * 0.06)
        .background(
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .fill(theme.vaultAccent)
        )
        .frame(width: heroSize * 0.72, height: heroSize * 0.72)
    }

    private func calcKey(_ symbol: String, size: CGFloat, accent: Bool, index: Int) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(accent ? theme.operatorKey : theme.digitKey)
            .overlay {
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(accent ? theme.accentForeground : theme.digitKeyForeground)
            }
            .frame(width: size, height: size)
            .scaleEffect(keysIn ? 1 : 0.55)
            .opacity(keysIn ? 1 : 0)
            .animation(
                reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.64).delay(Double(index) * 0.05),
                value: keysIn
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

            withAnimation(CalcTheme.softSpring) {
                showingCalculator = true
            }
            keysIn = true
            try? await Task.sleep(for: .milliseconds(1500))
            if Task.isCancelled { return }
        }
    }

    private func reset() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            showingCalculator = false
            keysIn = false
        }
    }

    private func showFinishedFrame() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            showingCalculator = true
            keysIn = true
        }
    }
}
