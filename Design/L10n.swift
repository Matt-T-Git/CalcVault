import Foundation

extension String {
    /// Looks up `self` in the String Catalog. Use for titles and labels built outside SwiftUI.
    var localized: String {
        String(localized: String.LocalizationValue(self))
    }
}
