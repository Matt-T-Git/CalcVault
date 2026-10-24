import Foundation

/// Secret fields for one password entry. The name lives on the vault item, not in this blob.
struct PasswordRecord: Codable, Equatable, Sendable {
    var username: String
    var password: String
    var site: String
    var notes: String

    init(username: String = "", password: String = "", site: String = "", notes: String = "") {
        self.username = username
        self.password = password
        self.site = site
        self.notes = notes
    }
}
