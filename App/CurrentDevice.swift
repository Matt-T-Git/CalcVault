import UIKit

/// Product name for the hardware running Calc: iPhone or iPad.
enum CurrentDevice {
    private static let lock = NSLock()
    /// Default until `record()` runs at launch. The idiom never changes after that.
    nonisolated(unsafe) private static var storedName = "iPhone"

    /// Safe to read from any isolation. Call `record()` once on the main actor first.
    static var name: String {
        lock.withLock { storedName }
    }

    @MainActor
    static func record() {
        let value = UIDevice.current.userInterfaceIdiom == .pad
            ? String(localized: "iPad")
            : String(localized: "iPhone")
        lock.withLock { storedName = value }
    }

    @MainActor
    static var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    @MainActor
    static var symbolName: String {
        isPad ? "ipad" : "iphone"
    }

    @MainActor
    static var transferSymbolName: String {
        isPad ? "ipad.and.arrow.forward" : "iphone.and.arrow.forward"
    }
}
