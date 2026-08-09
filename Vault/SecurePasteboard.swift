import UIKit

/// Puts vault images on the system pasteboard and clears them after a configurable TTL,
/// on lock, and when the app backgrounds.
@MainActor
enum SecurePasteboard {
    private static var clearTask: Task<Void, Never>?
    private static var changeCountAtCopy: Int?

    static func copyImage(_ image: UIImage) {
        clear()
        let pasteboard = UIPasteboard.general
        pasteboard.image = image
        changeCountAtCopy = pasteboard.changeCount

        let seconds = VaultConfig.load().clipboardClearSeconds
        guard seconds > 0 else { return }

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
    }
}
