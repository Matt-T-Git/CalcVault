import SwiftUI

/// Decorative loop: a crop frame on a photo, then location details.
struct VaultIntroEditScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 232.0
    @State private var showingDetails = false

    var body: some View {
        ZStack {
            photoCard
                .opacity(showingDetails ? 0 : 1)
                .scaleEffect(showingDetails ? 0.92 : 1)

            detailsCard
                .opacity(showingDetails ? 1 : 0)
                .scaleEffect(showingDetails ? 1 : 0.92)
        }
        .frame(height: heroSize)
        .accessibilityHidden(true)
        .task(id: "\(isActive)-\(reduceMotion)") {
            await play()
        }
    }

    private var photoCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(theme.vaultCard)
                .frame(width: heroSize * 0.62, height: heroSize * 0.72)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(theme.hairline, lineWidth: 1)
                }

            Image(systemName: "photo")
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(theme.vaultSecondary)

            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(theme.vaultAccent, lineWidth: 3)
                .frame(width: heroSize * 0.42, height: heroSize * 0.5)

            Image(systemName: "crop.rotate")
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.accentForeground)
                .padding(10)
                .background(Circle().fill(theme.vaultAccent))
                .offset(x: heroSize * 0.22, y: heroSize * 0.28)
        }
    }

    private var detailsCard: some View {
        VStack(spacing: 12) {
            detailRow(symbol: "info.circle", title: String(localized: "Info"))
            detailRow(symbol: "location.slash", title: String(localized: "Location off"))
        }
        .padding(16)
        .frame(width: heroSize * 0.72)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(theme.vaultCard)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(theme.hairline, lineWidth: 1)
        }
    }

    private func detailRow(symbol: String, title: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.vaultAccent)
                .frame(width: 28, height: 28)
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.primaryText)
            Spacer(minLength: 0)
        }
    }

    @MainActor
    private func play() async {
        showFinishedFrame()
        guard isActive, !reduceMotion else { return }

        while !Task.isCancelled {
            reset()
            try? await Task.sleep(for: .milliseconds(900))
            if Task.isCancelled { return }

            withAnimation(CalcTheme.tourSoftSpring) {
                showingDetails = true
            }
            try? await Task.sleep(for: .milliseconds(1600))
            if Task.isCancelled { return }
        }
    }

    private func reset() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            showingDetails = false
        }
    }

    private func showFinishedFrame() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            showingDetails = true
        }
    }
}
