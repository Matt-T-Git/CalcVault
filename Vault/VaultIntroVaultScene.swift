import SwiftUI

/// Decorative loop: photo cards fan in, then a lock closes over them.
struct VaultIntroVaultScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 232.0
    @State private var cardsVisible = 0
    @State private var lockClosed = false
    @State private var glowOn = false

    var body: some View {
        ZStack {
            Circle()
                .fill(theme.vaultAccent.opacity(glowOn ? 0.28 : 0.10))
                .frame(width: heroSize * 0.78, height: heroSize * 0.78)
                .blur(radius: 28)

            card(index: 0, rotation: -18, x: -34, y: 10)
            card(index: 1, rotation: 3, x: -2, y: 0)
            card(index: 2, rotation: 16, x: 32, y: 12)

            Image(systemName: "lock.fill")
                .font(.title.weight(.semibold))
                .foregroundStyle(theme.accentForeground)
                .padding(18)
                .background(Circle().fill(theme.vaultAccent))
                .scaleEffect(lockClosed ? 1 : 0.35)
                .opacity(lockClosed ? 1 : 0)
                .offset(y: lockClosed ? 8 : 28)
        }
        .frame(height: heroSize)
        .accessibilityHidden(true)
        .task(id: "\(isActive)-\(reduceMotion)") {
            await play()
        }
    }

    private func card(index: Int, rotation: Double, x: CGFloat, y: CGFloat) -> some View {
        let visible = cardsVisible > index
        return RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(theme.vaultCard)
            .overlay {
                VStack(alignment: .leading, spacing: 7) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.vaultAccent.opacity(index == 2 ? 0.55 : 0.28))
                        .frame(maxHeight: .infinity)
                    Capsule()
                        .fill(theme.vaultSecondary.opacity(0.45))
                        .frame(width: heroSize * 0.16, height: 5)
                    Capsule()
                        .fill(theme.vaultSecondary.opacity(0.22))
                        .frame(width: heroSize * 0.11, height: 5)
                }
                .padding(10)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(theme.hairline, lineWidth: 1)
            }
            .frame(width: heroSize * 0.36, height: heroSize * 0.46)
            .rotationEffect(.degrees(rotation))
            .offset(x: x, y: visible ? y : y + 26)
            .opacity(visible ? 1 : 0)
            .shadow(color: .black.opacity(theme.colorScheme == .dark ? 0.35 : 0.12), radius: 12, y: 8)
            .zIndex(Double(index))
    }

    @MainActor
    private func play() async {
        showFinishedFrame(animated: false)
        guard isActive, !reduceMotion else { return }

        while !Task.isCancelled {
            reset()
            try? await Task.sleep(for: .milliseconds(160))
            if Task.isCancelled { return }

            for count in 1...3 {
                withAnimation(CalcTheme.tourSpring) {
                    cardsVisible = count
                    if count == 2 { glowOn = true }
                }
                try? await Task.sleep(for: .milliseconds(260))
                if Task.isCancelled { return }
            }

            withAnimation(CalcTheme.tourSpring) {
                lockClosed = true
            }
            try? await Task.sleep(for: .milliseconds(1900))
            if Task.isCancelled { return }
        }
    }

    private func reset() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            cardsVisible = 0
            lockClosed = false
            glowOn = false
        }
    }

    private func showFinishedFrame(animated: Bool) {
        let apply = {
            cardsVisible = 3
            lockClosed = true
            glowOn = true
        }
        if animated {
            withAnimation(CalcTheme.tourSoftSpring, apply)
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction, apply)
        }
    }
}
