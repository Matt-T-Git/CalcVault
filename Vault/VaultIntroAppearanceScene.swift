import SwiftUI

/// Decorative loop: appearance modes, App Color swatches, and matching App Icons.
struct VaultIntroAppearanceScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 232.0
    @State private var selectedAccent = 0
    @State private var selectedAppearance = 0

    private let appearances = ["sun.max.fill", "moon.fill", "circle.lefthalf.filled"]
    private let accents = AppAccent.allCases

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                ForEach(Array(appearances.enumerated()), id: \.offset) { index, symbol in
                    Image(systemName: symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(
                            selectedAppearance == index ? theme.accentForeground : theme.vaultAccent
                        )
                        .frame(width: heroSize * 0.2, height: heroSize * 0.2)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(selectedAppearance == index ? theme.vaultAccent : theme.vaultCard)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(
                                    selectedAppearance == index ? theme.primaryText : theme.hairline,
                                    lineWidth: selectedAppearance == index ? 2 : 1
                                )
                        }
                }
            }

            HStack(spacing: 8) {
                ForEach(Array(accents.enumerated()), id: \.offset) { index, accent in
                    ZStack {
                        Circle()
                            .fill(accent.swatch)
                            .frame(width: heroSize * 0.1, height: heroSize * 0.1)
                        if selectedAccent == index {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(accent.foreground)
                        }
                    }
                    .overlay {
                        if selectedAccent == index {
                            Circle()
                                .stroke(theme.primaryText, lineWidth: 2)
                                .padding(-3)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                ForEach(Array(accents.enumerated()), id: \.offset) { index, accent in
                    ThemedAppIconView(accent: accent)
                        .frame(width: heroSize * 0.1, height: heroSize * 0.1)
                        .overlay {
                            if selectedAccent == index {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(theme.primaryText, lineWidth: 2)
                                    .padding(-3)
                            }
                        }
                }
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
            try? await Task.sleep(for: .milliseconds(220))
            if Task.isCancelled { return }

            for index in accents.indices {
                withAnimation(CalcTheme.tourSpring) {
                    selectedAccent = index
                    selectedAppearance = index % appearances.count
                }
                try? await Task.sleep(for: .milliseconds(320))
                if Task.isCancelled { return }
            }
            try? await Task.sleep(for: .milliseconds(900))
        }
    }

    private func reset() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            selectedAccent = 0
            selectedAppearance = 0
        }
    }

    private func showFinishedFrame() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            selectedAccent = accents.count - 1
            selectedAppearance = appearances.count - 1
        }
    }
}
