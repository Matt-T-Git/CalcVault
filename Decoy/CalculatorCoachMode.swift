import Foundation

enum CalculatorCoachMode {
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
        case .onboarding: String(localized: "Closes the Memory guide and shows the calculator.")
        case .guide: String(localized: "Closes the guide.")
        }
    }
}
