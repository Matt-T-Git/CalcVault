import SwiftUI
import UIKit

/// Blanks sensitive UI while screen recording / AirPlay mirroring is active.
struct ScreenCaptureProtector: ViewModifier {
    let enabled: Bool
    @State private var isCaptured = false

    func body(content: Content) -> some View {
        ZStack {
            content
                .accessibilityHidden(enabled && isCaptured)
            if enabled, isCaptured {
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: 12) {
                        Image(systemName: "eye.slash")
                            .font(.largeTitle)
                            .accessibilityHidden(true)
                        Text("Display Hidden")
                            .font(.headline)
                    }
                    .foregroundStyle(.white)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isModal)
                .transition(.opacity)
            }
        }
        .onAppear {
            isCaptured = UIScreen.main.isCaptured
        }
        .onChange(of: enabled) { _, _ in
            isCaptured = UIScreen.main.isCaptured
        }
        .onChange(of: isCaptured) { _, captured in
            if enabled, captured {
                CalcAccessibility.announce(String(localized: "Display Hidden"))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
            withAnimation(.easeInOut(duration: 0.2)) {
                isCaptured = UIScreen.main.isCaptured
            }
        }
    }
}

extension View {
    func protectFromScreenCapture(enabled: Bool) -> some View {
        modifier(ScreenCaptureProtector(enabled: enabled))
    }
}
