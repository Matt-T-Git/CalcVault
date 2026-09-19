import Foundation

enum VaultIntroMode {
    case onboarding
    case guide

    var showsSkip: Bool { self == .onboarding }

    var finishTitle: String {
        switch self {
        case .onboarding: String(localized: "Get started")
        case .guide: String(localized: "Done")
        }
    }

    var finishHint: String {
        switch self {
        case .onboarding: String(localized: "Closes the tour and opens Vault.")
        case .guide: String(localized: "Closes the guide.")
        }
    }
}
