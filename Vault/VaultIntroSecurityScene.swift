import SwiftUI

struct VaultIntroSecurityScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 232.0
    @State private var visibleCount = 0
    @State private var destinationIndex = 0

    private let tiles = ["lock.badge.clock", "eye.slash", "rectangle.on.rectangle", "bolt.shield"]
    private let destinations = [
        "plus.forwardslash.minus",
        "safari",
        "map",
        "music.note",
        "cloud.sun",
    ]

    var body: some View {
        VStack(spacing: 12) {
            let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(Array(tiles.enumerated()), id: \.offset) { index, symbol in
                    Image(systemName: symbol)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(theme.vaultAccent)
                        .frame(width: heroSize * 0.24, height: heroSize * 0.24)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(theme.vaultCard)
                        )
                        .scaleEffect(visibleCount > index ? 1 : 0.7)
                        .opacity(visibleCount > index ? 1 : 0)
                }
            }

            HStack(spacing: 8) {
                ForEach(Array(destinations.enumerated()), id: \.offset) { index, symbol in
                    Image(systemName: symbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(
                            destinationIndex == index ? theme.accentForeground : theme.vaultAccent
                        )
                        .frame(width: heroSize * 0.14, height: heroSize * 0.14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(destinationIndex == index ? theme.vaultAccent : theme.vaultCard)
                        )
                }
            }
            .opacity(visibleCount >= tiles.count ? 1 : 0)
        }
        .padding(.horizontal, 20)
        .frame(height: heroSize)
        .accessibilityHidden(true)
        .task(id: "\(isActive)-\(reduceMotion)") {
            await play()
        }
    }

    @MainActor
    private func play() async {
        visibleCount = tiles.count
        destinationIndex = destinations.count - 1
        guard isActive, !reduceMotion else { return }
        while !Task.isCancelled {
            reset()
            try? await Task.sleep(for: .milliseconds(160))
            if Task.isCancelled { return }
            for count in 1...tiles.count {
                withAnimation(CalcTheme.tourSpring) {
                    visibleCount = count
                }
                try? await Task.sleep(for: .milliseconds(220))
                if Task.isCancelled { return }
            }
            for index in destinations.indices {
                withAnimation(CalcTheme.tourSpring) {
                    destinationIndex = index
                }
                try? await Task.sleep(for: .milliseconds(280))
                if Task.isCancelled { return }
            }
            try? await Task.sleep(for: .milliseconds(900))
        }
    }

    private func reset() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            visibleCount = 0
            destinationIndex = 0
        }
    }
}
