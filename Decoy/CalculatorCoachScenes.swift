import SwiftUI

struct CalculatorCoachHoldKeyScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 220.0
    @State private var pressed = false
    @State private var ring: CGFloat = 0.12

    var body: some View {
        ZStack {
            Circle()
                .stroke(theme.operatorKey.opacity(0.35), lineWidth: 6)
                .frame(width: heroSize * 0.62, height: heroSize * 0.62)
                .scaleEffect(0.85 + ring * 0.2)
                .opacity(0.35 + ring * 0.5)

            Text("AC")
                .font(.system(size: heroSize * 0.145, weight: .medium, design: .rounded))
                .foregroundStyle(theme.utilityKeyForeground)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .frame(width: heroSize * 0.38, height: heroSize * 0.38)
                .background(Circle().fill(theme.utilityKey))
                .scaleEffect(pressed ? 0.92 : 1)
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
            withAnimation(CalcTheme.tourSoftSpring) {
                pressed = true
                ring = 1
            }
            try? await Task.sleep(for: .milliseconds(1100))
            if Task.isCancelled { return }
            withAnimation(CalcTheme.tourSpring) {
                pressed = false
                ring = 0.12
            }
            try? await Task.sleep(for: .milliseconds(700))
        }
    }

    private func showFinishedFrame() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            pressed = true
            ring = 1
        }
    }
}

struct CalculatorCoachHoldDisplayScene: View {
    let isActive: Bool

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var heroSize = 220.0
    @State private var held = false

    var body: some View {
        VStack(spacing: 16) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(theme.displayBackground)
                .overlay(alignment: .trailing) {
                    Text("0")
                        .font(.title.weight(.medium))
                        .foregroundStyle(theme.displayText)
                        .monospacedDigit()
                        .padding(.trailing, 22)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(theme.operatorKey.opacity(held ? 0.9 : 0.2), lineWidth: 3)
                }
                .frame(width: heroSize * 0.82, height: heroSize * 0.32)
                .scaleEffect(held ? 0.98 : 1)

            Text("Hold")
                .font(.headline)
                .foregroundStyle(theme.operatorKey)
                .opacity(held ? 1 : 0.45)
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
            withAnimation(CalcTheme.tourSoftSpring) {
                held = true
            }
            try? await Task.sleep(for: .milliseconds(1100))
            if Task.isCancelled { return }
            withAnimation(CalcTheme.tourSpring) {
                held = false
            }
            try? await Task.sleep(for: .milliseconds(650))
        }
    }

    private func showFinishedFrame() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            held = true
        }
    }
}
