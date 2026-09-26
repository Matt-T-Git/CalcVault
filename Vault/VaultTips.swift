import SwiftUI
import TipKit

struct CalculatorMemoryTip: Tip {
    var title: Text {
        Text("Store Memory")
    }

    var message: Text? {
        Text("Hold AC, then choose a code of at least 8 characters.")
    }

    var image: Image? {
        nil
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
    var title: Text {
        Text("Open Settings")
    }

    var message: Text? {
        Text("Auto-lock, a decoy vault, Panic Mode, and screen capture live in Settings.")
    }

    var image: Image? {
        Image(systemName: "gearshape")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultFavouritesTip: Tip {
    var title: Text {
        Text("Favourites")
    }

    var message: Text? {
        Text("Long-press an item and choose Favourite to find it here.")
    }

    var image: Image? {
        Image(systemName: "star")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultTabsTip: Tip {
    var title: Text {
        Text("Media tabs")
    }

    var message: Text? {
        Text("Filter the library by photos, videos, audio, or files.")
    }

    var image: Image? {
        Image(systemName: "square.grid.2x2")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSelectTip: Tip {
    var title: Text {
        Text("Select items")
    }

    var message: Text? {
        Text("Select several items to move, share, or delete them together.")
    }

    var image: Image? {
        Image(systemName: "checkmark.circle")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSlideshowTip: Tip {
    var title: Text {
        Text("Play a slideshow")
    }

    var message: Text? {
        Text("Photos, videos, and audio play from this button.")
    }

    var image: Image? {
        Image(systemName: "play.rectangle.fill")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultLockTip: Tip {
    var title: Text {
        Text("Lock vault")
    }

    var message: Text? {
        Text("Returns you to the calculator. Hold AC to come back.")
    }

    var image: Image? {
        Image(systemName: "lock.fill")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSettingsSecurityTip: Tip {
    var title: Text {
        Text("Security")
    }

    var message: Text? {
        Text("Auto-lock, screen capture protection, and Face ID stay in this section. You can also change your code.")
    }

    var image: Image? {
        Image(systemName: "lock.shield")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSettingsLookTip: Tip {
    var title: Text {
        Text("Calculator and look")
    }

    var message: Text? {
        Text("Scientific Mode adds extra keys on the calculator. Appearance, App Color, and App Icon change the look.")
    }

    var image: Image? {
        Image(systemName: "paintpalette")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSettingsDecoyTip: Tip {
    var title: Text {
        Text("Decoy Vault")
    }

    var message: Text? {
        Text("A separate code opens a harmless vault. Set this up only from the real vault.")
    }

    var image: Image? {
        Image(systemName: "rectangle.on.rectangle")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSettingsPanicTip: Tip {
    var title: Text {
        Text("Panic Mode")
    }

    var message: Text? {
        Text("Locks Memory, then can open the calculator, Safari, Maps, Music, or Weather. Choose shake, flick, face-down, or flip. Test Panic Mode locks without opening another app.")
    }

    var image: Image? {
        Image(systemName: "bolt.shield")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSettingsSlideshowsTip: Tip {
    var title: Text {
        Text("Slideshows")
    }

    var message: Text? {
        Text("Set how long photos stay on screen and how fast videos play.")
    }

    var image: Image? {
        Image(systemName: "play.rectangle")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSettingsClipboardTip: Tip {
    var title: Text {
        Text("Clipboard")
    }

    var message: Text? {
        Text("Copied images leave the pasteboard after this delay, and always when Memory locks.")
    }

    var image: Image? {
        Image(systemName: "doc.on.clipboard")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
    }
}

struct VaultSettingsHelpTip: Tip {
    var title: Text {
        Text("Replay the tour")
    }

    var message: Text? {
        Text("Open the Vault tour again, or how to hold AC and the display to open Memory.")
    }

    var image: Image? {
        Image(systemName: "lightbulb")
    }

    var options: [any TipOption] {
        [MaxDisplayCount(1)]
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
    static let settingsSecurityTip = VaultSettingsSecurityTip()
    static let settingsLookTip = VaultSettingsLookTip()
    static let settingsDecoyTip = VaultSettingsDecoyTip()
    static let settingsPanicTip = VaultSettingsPanicTip()
    static let settingsSlideshowsTip = VaultSettingsSlideshowsTip()
    static let settingsClipboardTip = VaultSettingsClipboardTip()
    static let settingsHelpTip = VaultSettingsHelpTip()

    static func configure() {
        do {
            try Tips.configure([
                .displayFrequency(.immediate)
            ])
        } catch {
            // Already configured in this process (tests, SwiftUI previews).
        }
    }
}

extension View {
    func vaultPopoverTip(
        _ tip: some Tip,
        enabled: Bool,
        onDismiss: (() -> Void)? = nil
    ) -> some View {
        modifier(VaultPopoverTipModifier(tip: tip, isEnabled: enabled, onDismiss: onDismiss))
    }
}

private struct VaultPopoverTipModifier<TipType: Tip>: ViewModifier {
    let tip: TipType
    let isEnabled: Bool
    let onDismiss: (() -> Void)?
    @State private var isPresented = true

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.popoverTip(tip, isPresented: presented)
        } else if isEnabled {
            content.popoverTip(tip)
        } else {
            content
        }
    }

    private var presented: Binding<Bool> {
        Binding(
            get: { isEnabled && isPresented },
            set: { newValue in
                guard isEnabled else { return }
                isPresented = newValue
                if !newValue {
                    onDismiss?()
                }
            }
        )
    }
}
