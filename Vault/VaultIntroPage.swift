import Foundation

enum VaultIntroPage: Int, CaseIterable, Identifiable {
    case vault
    case add
    case browse
    case play
    case edit
    case lock
    case security
    case appearance
    case backup
    case transfer

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .vault: String(localized: "Your Vault")
        case .add: String(localized: "Add items")
        case .browse: String(localized: "Find items")
        case .play: String(localized: "Play and view")
        case .edit: String(localized: "Edit photos and details")
        case .lock: String(localized: "Lock when you are done")
        case .security: String(localized: "Extra security")
        case .appearance: String(localized: "Appearance")
        case .backup: String(localized: "Encrypted iCloud backup")
        case .transfer: String(localized: "Move to another device")
        }
    }

    var message: String {
        switch self {
        case .vault:
            String(localized: "Items you import stay in encrypted Memory on this device.")
        case .add:
            String(localized: "Photos, videos, audio, and files from the plus menu. They appear in the matching tab.")
        case .browse:
            String(localized: "Switch Photos, Videos, Audio, and Files in the tabs. Favourites and folders sit above the grid. Hide from All keeps an item in its folder and out of All.")
        case .play:
            String(localized: "Tap an item to open it. Slideshow plays photos, videos, or audio from the current tab.")
        case .edit:
            String(localized: "Crop, rotate, or draw on a photo in Memory. Info lets you change or remove details such as location before you share.")
        case .lock:
            String(localized: "The lock button returns you to the calculator. Hold AC and enter your code to come back. Hold the display if Face ID is on. Auto-lock can lock for you.")
        case .security:
            String(localized: "Settings has auto-lock, screen capture protection, and a decoy vault with a separate code. Panic Mode can use shake, flick, face-down, or flip, then open the calculator, Safari, Maps, Music, or Weather. Test Panic Mode locks Memory without opening another app.")
        case .appearance:
            String(localized: "Settings has Light, Dark, and System. App Color changes buttons and highlights. App Icon is the Home Screen icon, including dark and tinted versions. Backgrounds stay the same.")
        case .backup:
            String(localized: "Turn on backup in Settings. Files upload already encrypted. Only your recovery key can restore them. If a backup is already in iCloud, setup offers restore on this device.")
        case .transfer:
            String(localized: "Transfer copies Memory straight to a nearby device. Nothing is uploaded. Scan, check the 6-digit match, then unlock with the same code.")
        }
    }
}
