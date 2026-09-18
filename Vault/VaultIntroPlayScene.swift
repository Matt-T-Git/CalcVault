import SwiftUI

struct VaultIntroPlayScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 232.0
    @State private var playing = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(theme.vaultCard)
                .frame(width: heroSize * 0.72, height: heroSize * 0.5)
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(theme.hairline, lineWidth: 1)
                }

            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(theme.accentForeground)
                .padding(22)
                .background(Circle().fill(theme.vaultAccent))
                .scaleEffect(playing ? 1 : 0.92)
        }
        .frame(height: heroSize)
        .accessibilityHidden(true)
        .task(id: "\(isActive)-\(reduceMotion)") {
            await play()
        }
    }

    @MainActor
    private func play() async {
        playing = true
        guard isActive, !reduceMotion else { return }
        while !Task.isCancelled {
            withAnimation(CalcTheme.tourSpring) {
                playing.toggle()
            }
            try? await Task.sleep(for: .milliseconds(1000))
        }
    }
}
