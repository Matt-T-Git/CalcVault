import SwiftUI

/// Launch animation: the calculator mark assembles itself, then hands over to the app.
///
/// Deliberately shows nothing but calculator branding — a splash hinting at private storage would
/// undo the disguise for anyone glancing at the screen.
struct SplashView: View {
    var onFinished: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.calcTheme) private var theme

    @State private var markIn = false
    @State private var keysIn = false
    @State private var titleIn = false
    @State private var readout = 0

    private let keypadBackground = Color(red: 0.05, green: 0.05, blue: 0.06)
    private let bodyDark = Color(red: 0.09, green: 0.10, blue: 0.12)
    private let keyGray = Color(red: 0.24, green: 0.26, blue: 0.30)

    var body: some View {
        ZStack {
            keypadBackground
                .ignoresSafeArea()

            VStack(spacing: 22) {
                Spacer(minLength: 0)

                mark
                    .frame(width: 172, height: 172)
                    .scaleEffect(markIn ? 1 : 0.82)
                    .opacity(markIn ? 1 : 0)

                Text("Calc")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .opacity(titleIn ? 1 : 0)
                    .offset(y: titleIn ? 0 : 6)

                Spacer(minLength: 0)

                Text("© 2026 Dinky Apps")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.bottom, 8)
            }
        }
        .environment(\.dynamicTypeSize, .large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Calculator. Copyright 2026 Dinky Apps.")
        .accessibilityHint("Loading calculator.")
        .accessibilityAction(named: "Continue") {
            onFinished()
        }
        .task { await runTimeline() }
    }

    private var mark: some View {
        RoundedRectangle(cornerRadius: 42, style: .continuous)
            .fill(theme.vaultAccent)
            .overlay {
                VStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(red: 0.04, green: 0.045, blue: 0.055))
                        .frame(height: 28)
                        .overlay(alignment: .trailing) {
                            Text("\(readout)")
                                .font(.system(.subheadline, design: .rounded).weight(.medium))
                                .foregroundStyle(.white)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .padding(.trailing, 9)
                        }

                    VStack(spacing: 9) {
                        HStack(spacing: 9) {
                            key("plus", index: 0)
                            key("minus", index: 1)
                        }
                        HStack(spacing: 9) {
                            key("multiply", index: 2)
                            key("divide", index: 3, isAccent: true)
                        }
                    }
                }
                .padding(13)
                .background(
                    // Concentric with the outer radius, less the inset.
                    RoundedRectangle(cornerRadius: 25, style: .continuous)
                        .fill(bodyDark)
                )
                .padding(17)
            }
    }

    private func key(_ symbol: String, index: Int, isAccent: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(isAccent ? theme.vaultAccent : keyGray)
            .overlay {
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isAccent ? theme.accentForeground : .white)
                    .accessibilityHidden(true)
            }
            .scaleEffect(keysIn ? 1 : 0.55)
            .opacity(keysIn ? 1 : 0)
            .animation(
                .spring(response: 0.36, dampingFraction: 0.64).delay(Double(index) * 0.06),
                value: keysIn
            )
    }

    @MainActor
    private func runTimeline() async {
        if reduceMotion {
            onFinished()
            return
        }

        withAnimation(.spring(response: 0.5, dampingFraction: 0.74)) {
            markIn = true
        }

        try? await Task.sleep(for: .milliseconds(170))
        keysIn = true

        // Reads like a calculation settling, rather than a progress indicator.
        for step in [7, 42, 128, 1024] {
            try? await Task.sleep(for: .milliseconds(125))
            withAnimation(.easeOut(duration: 0.18)) {
                readout = step
            }
        }

        try? await Task.sleep(for: .milliseconds(110))
        withAnimation(.easeOut(duration: 0.3)) {
            titleIn = true
        }

        try? await Task.sleep(for: .milliseconds(480))
        onFinished()
    }
}

#Preview("Splash") {
    SplashView(onFinished: {})
}

#Preview("Splash — Changed Color") {
    SplashView(onFinished: {})
        .environment(\.calcTheme, CalcTheme(colorScheme: .dark, accent: .blue))
}
