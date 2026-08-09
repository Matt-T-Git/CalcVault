import SwiftUI
import UIKit

/// Activity controller wrapper for sharing a temporary decrypted file.
struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var onComplete: (() -> Void)?

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.excludedActivityTypes = Self.excludedTypes
        if #available(iOS 18.0, *) {
            // Hides the share-sheet suggestion rows that surface Ask Siri / people picks.
            controller.excludedActivitySectionTypes = [.peopleSuggestions]
        }
        controller.completionWithItemsHandler = { _, _, _, _ in
            onComplete?()
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}

    /// Known Ask Siri / Siri suggestion activity identifiers across recent iOS versions.
    private static let excludedTypes: [UIActivity.ActivityType] = [
        .init(rawValue: "com.apple.siri.SiriSuggestions"),
        .init(rawValue: "com.apple.Siri.ShareExtension"),
        .init(rawValue: "com.apple.UIKit.activity.AskSiri"),
        .init(rawValue: "com.apple.Sharing.AskSiri"),
        .init(rawValue: "com.apple.siri.share.AskSiri"),
        .init(rawValue: "com.apple.AskSiri")
    ]
}
