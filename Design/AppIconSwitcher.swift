import UIKit

/// Applies the Home Screen icon that matches an `AppAccent`.
///
/// Orange is the primary catalog icon (`setAlternateIconName(nil)`). Every
/// other colour is an alternate asset named `AppIcon` + the accent title.
enum AppIconSwitcher {
    @MainActor
    static func apply(_ icon: AppAccent) async throws {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        let name = icon.alternateIconName
        guard UIApplication.shared.alternateIconName != name else { return }
        try await UIApplication.shared.setAlternateIconName(name)
    }

    @MainActor
    static func synchronize(to icon: AppAccent) async {
        do {
            try await apply(icon)
        } catch {
            // Launch must not fail if the device cannot change icons.
        }
    }

    @MainActor
    static var currentIcon: AppAccent {
        AppAccent.allCases.first { $0.alternateIconName == UIApplication.shared.alternateIconName } ?? .orange
    }
}
