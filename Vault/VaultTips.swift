import SwiftUI
import TipKit

struct CalculatorMemoryTip: Tip {
    var title: Text {
        Text("Store Memory")
    }

    var message: Text? {
        Text("Hold C, then choose a code of at least 8 characters.")
    }

    var image: Image? {
        Image(systemName: "c.circle")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(3)]
    }
}

struct VaultImportTip: Tip {
    var title: Text {
        Text("Add items")
    }

    var message: Text? {
        Text("Use the plus menu to take a photo or import from Photos or Files.")
    }

    var image: Image? {
        Image(systemName: "plus")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSettingsTip: Tip {
    @Parameter
    static var isUnlocked: Bool = false

    var title: Text {
        Text("Extra security")
    }

    var message: Text? {
        Text("Auto-lock, a decoy vault, Panic Mode, and screen capture live in Settings.")
    }

    var image: Image? {
        Image(systemName: "gearshape")
    }

    var rules: [Rule] {
        #Rule(Self.$isUnlocked) { $0 }
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultFavouritesTip: Tip {
    @Parameter
    static var isUnlocked: Bool = false

    var title: Text {
        Text("Favourites")
    }

    var message: Text? {
        Text("Long-press an item and choose Favourite to find it here.")
    }

    var image: Image? {
        Image(systemName: "star")
    }

    var rules: [Rule] {
        #Rule(Self.$isUnlocked) { $0 }
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultTabsTip: Tip {
    @Parameter
    static var isUnlocked: Bool = false

    var title: Text {
        Text("Media tabs")
    }

    var message: Text? {
        Text("Filter the library by photos, videos, audio, or files.")
    }

    var image: Image? {
        Image(systemName: "square.grid.2x2")
    }

    var rules: [Rule] {
        #Rule(Self.$isUnlocked) { $0 }
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSelectTip: Tip {
    @Parameter
    static var isUnlocked: Bool = false

    @Parameter
    static var hasItems: Bool = false

    var title: Text {
        Text("Select items")
    }

    var message: Text? {
        Text("Select several items to move, share, or delete them together.")
    }

    var image: Image? {
        Image(systemName: "checkmark.circle")
    }

    var rules: [Rule] {
        #Rule(Self.$isUnlocked) { $0 }
        #Rule(Self.$hasItems) { $0 }
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSlideshowTip: Tip {
    @Parameter
    static var isUnlocked: Bool = false

    @Parameter
    static var hasItems: Bool = false

    var title: Text {
        Text("Play a slideshow")
    }

    var message: Text? {
        Text("Photos, videos, and audio play from this button.")
    }

    var image: Image? {
        Image(systemName: "play.rectangle.fill")
    }

    var rules: [Rule] {
        #Rule(Self.$isUnlocked) { $0 }
        #Rule(Self.$hasItems) { $0 }
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultLockTip: Tip {
    @Parameter
    static var isReady: Bool = false

    var title: Text {
        Text("Lock vault")
    }

    var message: Text? {
        Text("Returns you to the calculator. Hold C to come back.")
    }

    var image: Image? {
        Image(systemName: "lock.fill")
    }

    var rules: [Rule] {
        #Rule(Self.$isReady) { $0 }
    }

    var options: [any TipOption] {
        [MaxDisplayCount(3)]
    }
}

enum VaultTipCoordinator {
    static let importTip = VaultImportTip()
    static let settingsTip = VaultSettingsTip()
    static let favouritesTip = VaultFavouritesTip()
    static let tabsTip = VaultTabsTip()
    static let selectTip = VaultSelectTip()
    static let slideshowTip = VaultSlideshowTip()
    static let lockTip = VaultLockTip()

    static func configure() {
        do {
            try Tips.configure([
                .displayFrequency(.immediate)
            ])
        } catch {
            // Already configured in this process (tests, SwiftUI previews).
        }
    }

    static func invalidateImport() {
        importTip.invalidate(reason: .actionPerformed)
        VaultSettingsTip.isUnlocked = true
    }

    static func invalidateSettings() {
        settingsTip.invalidate(reason: .actionPerformed)
        VaultFavouritesTip.isUnlocked = true
        VaultTabsTip.isUnlocked = true
    }

    static func invalidateFavourites() {
        favouritesTip.invalidate(reason: .actionPerformed)
        VaultSelectTip.isUnlocked = true
        VaultSlideshowTip.isUnlocked = true
    }

    static func invalidateTabs() {
        tabsTip.invalidate(reason: .actionPerformed)
        VaultSelectTip.isUnlocked = true
        VaultSlideshowTip.isUnlocked = true
    }

    static func updateLibraryAvailability(_ hasItems: Bool) {
        VaultSelectTip.hasItems = hasItems
        if !hasItems, VaultSelectTip.isUnlocked {
            VaultLockTip.isReady = true
        }
    }

    static func updateSlideshowAvailability(_ hasItems: Bool) {
        VaultSlideshowTip.hasItems = hasItems
        if !hasItems, VaultSlideshowTip.isUnlocked {
            VaultLockTip.isReady = true
        }
    }

    static func invalidateSelect() {
        selectTip.invalidate(reason: .actionPerformed)
        VaultSlideshowTip.isUnlocked = true
        VaultLockTip.isReady = true
    }

    static func invalidateSlideshow() {
        slideshowTip.invalidate(reason: .actionPerformed)
        VaultLockTip.isReady = true
    }

    static func invalidateLock() {
        lockTip.invalidate(reason: .actionPerformed)
    }
}

extension View {
    @ViewBuilder
    func vaultPopoverTip(_ tip: some Tip, enabled: Bool) -> some View {
        if enabled {
            popoverTip(tip)
        } else {
            self
        }
    }
}
