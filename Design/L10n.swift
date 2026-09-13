import Foundation

extension String {
    /// Looks up `self` in Localizable.strings. Use for titles and labels built outside SwiftUI.
    var localized: String {
        String(localized: String.LocalizationValue(self))
    }
}
