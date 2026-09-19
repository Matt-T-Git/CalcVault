import SwiftUI

extension View {
    /// Input configuration shared by every field that accepts a vault code.
    ///
    /// Codes are alphanumeric, so these fields use the standard keyboard. That
    /// makes `textContentType(nil)` load-bearing rather than cosmetic: with a
    /// content type set, AutoFill offers to save the code to the Passwords
    /// app, which would put a visible "Calc" entry in front of anyone who
    /// opens it and sync the code through iCloud Keychain. Both defeat the
    /// point of the app.
    ///
    /// Autocapitalisation is off because it would silently change a code
    /// between the screen that sets it and the screen that checks it.
    func vaultCodeField() -> some View {
        textContentType(nil)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }
}
