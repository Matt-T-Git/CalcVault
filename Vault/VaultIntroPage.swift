import Foundation

enum VaultIntroPage: Int, CaseIterable, Identifiable {
    case vault
    case add
    case browse
    case play
    case lock
    case security

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .vault: String(localized: "Your Vault")
        case .add: String(localized: "Add items")
        case .browse: String(localized: "Find items")
        case .play: String(localized: "Play and view")
        case .lock: String(localized: "Lock when you are done")
        case .security: String(localized: "Extra security")
        }
    }

    var message: String {
        switch self {
        case .vault:
            String(localized: "Items you import stay in encrypted Memory on this device.")
        case .add:
            String(localized: "Photos, videos, audio, and files from the plus menu. They appear in the matching tab.")
        case .browse:
            String(localized: "Switch Photos, Videos, Audio, and Files in the tabs. Favourites and folders sit above the grid.")
        case .play:
            String(localized: "Tap an item to open it. Slideshow plays photos, videos, or audio from the current tab.")
        case .lock:
            String(localized: "The lock button returns you to the calculator. Hold AC and enter your code to come back. Hold the display if Face ID is on. Auto-lock can lock for you.")
        case .security:
            String(localized: "Settings has auto-lock, screen capture protection, a decoy vault with a separate code, and Panic Mode.")
        }
    }
}
