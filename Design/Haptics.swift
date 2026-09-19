import UIKit

/// Feedback generators are main-actor isolated, and every caller is already
/// a SwiftUI view or a `@MainActor` type, so declaring the isolation here
/// costs nothing at the call sites.
@MainActor
enum Haptics {
    static func keyTap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7)
    }

    static func operatorTap() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.8)
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
