import SwiftUI
import UIKit

/// Blanks sensitive UI while screen recording / AirPlay mirroring is active.
struct ScreenCaptureProtector: ViewModifier {
    @State private var isCaptured = UIScreen.main.isCaptured

    func body(content: Content) -> some View {
        ZStack {
            content
            if isCaptured {
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: 12) {
                        Image(systemName: "eye.slash")
                            .font(.largeTitle)
                        Text("Display Hidden")
                            .font(.headline)
                    }
                    .foregroundStyle(.white)
                }
                .transition(.opacity)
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
    func protectFromScreenCapture() -> some View {
        modifier(ScreenCaptureProtector())
    }
}
