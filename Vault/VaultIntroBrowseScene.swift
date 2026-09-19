import SwiftUI

struct VaultIntroBrowseScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 232.0
    @State private var highlight = 0

    private let tabs = ["photo", "video", "waveform", "doc"]

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(Array(tabs.enumerated()), id: \.offset) { index, symbol in
                    Image(systemName: symbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(highlight == index ? theme.accentForeground : theme.primaryText)
                        .frame(width: heroSize * 0.16, height: heroSize * 0.16)
                        .background(
                            Capsule().fill(highlight == index ? theme.vaultAccent : theme.vaultCard)
                        )
                }
            }

            HStack(spacing: 8) {
                Label("All", systemImage: "square.grid.2x2")
                Label("Favourites", systemImage: "star.fill")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(theme.primaryText)
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(theme.vaultCard))

            HStack(spacing: 8) {
                Label("Folder", systemImage: "folder.fill")
                Label("Hide from All", systemImage: "eye.slash")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(theme.primaryText)
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(theme.vaultCard))
        }
        .frame(height: heroSize)
        .accessibilityHidden(true)
        .task(id: "\(isActive)-\(reduceMotion)") {
            await play()
        }
    }

    @MainActor
    private func play() async {
        highlight = 0
        guard isActive, !reduceMotion else { return }
        while !Task.isCancelled {
            for index in tabs.indices {
                withAnimation(CalcTheme.tourSpring) {
                    highlight = index
                }
                try? await Task.sleep(for: .milliseconds(560))
                if Task.isCancelled { return }
            }
        }
    }
}
