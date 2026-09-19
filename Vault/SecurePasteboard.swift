import UIKit
import UniformTypeIdentifiers

/// Puts vault images and secrets on the system pasteboard and clears them after
/// a configurable TTL, on lock, and when the app backgrounds.
@MainActor
enum SecurePasteboard {
    private static var clearTask: Task<Void, Never>?
    private static var changeCountAtCopy: Int?

    static func copyImage(_ image: UIImage, clearAfter seconds: Int? = nil) {
        clear()
        UIPasteboard.general.image = image
        armClear(after: seconds)
    }

    /// Copies a secret such as a recovery key.
    ///
    /// Marked local-only and expiring so the value does not reach Universal
    /// Clipboard on the user's other devices, and so the system drops it even
    /// if the app is killed before the clear task runs.
    static func copySecret(_ text: String, clearAfter seconds: Int? = nil) {
        clear()
        let pasteboard = UIPasteboard.general
        var options: [UIPasteboard.OptionsKey: Any] = [.localOnly: true]
        if let seconds, seconds > 0 {
            options[.expirationDate] = Date().addingTimeInterval(TimeInterval(seconds))
        }
        pasteboard.setItems([[UTType.utf8PlainText.identifier: text]], options: options)
        armClear(after: seconds)
    }

    private static func armClear(after seconds: Int?) {
        changeCountAtCopy = UIPasteboard.general.changeCount

        guard let seconds, seconds > 0 else { return }

        clearTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            clearIfStillOurs()
        }
    }

    static func clear() {
        clearTask?.cancel()
        clearTask = nil
        clearIfStillOurs()
        changeCountAtCopy = nil
    }

    /// Clears only if the pasteboard still holds our copy (user hasn't overwritten it).
    private static func clearIfStillOurs() {
        let pasteboard = UIPasteboard.general
        if let changeCountAtCopy, pasteboard.changeCount != changeCountAtCopy {
            return
        }
        if pasteboard.hasImages {
            pasteboard.image = nil
        }
        if pasteboard.hasStrings {
            pasteboard.items = []
        }
    }
}
