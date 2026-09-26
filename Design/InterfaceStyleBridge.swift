import SwiftUI
import UIKit

extension AppAppearance {
    var userInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .dark: .dark
        case .light: .light
        case .system: .unspecified
        }
    }
}

/// Pushes Light/Dark and accent tint into UIKit hosts (sheets, toolbars, menu pickers).
/// SwiftUI's `preferredColorScheme` and `.tint` often leave already-presented UIKit controls stale.
struct InterfaceStyleBridge: UIViewRepresentable {
    var style: UIUserInterfaceStyle
    var tint: UIColor

    func makeUIView(context: Context) -> BridgeView {
        let view = BridgeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.style = style
        view.tint = tint
        return view
    }

    func updateUIView(_ view: BridgeView, context: Context) {
        view.style = style
        view.tint = tint
    }

    final class BridgeView: UIView {
        var style: UIUserInterfaceStyle = .unspecified {
            didSet { apply() }
        }

        var tint: UIColor = .clear {
            didSet { apply() }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            apply()
        }

        private func apply() {
            InterfaceStyleBridge.apply(style, tint: tint, from: self)
        }
    }

    @MainActor
    fileprivate static func apply(_ style: UIUserInterfaceStyle, tint: UIColor, from view: UIView) {
        apply(style, tint: tint, to: view)

        var controller = view.parentViewController
        while let current = controller {
            apply(style, tint: tint, to: current)
            // A sheet only needs its own controller. Walking into the presenter
            // restyles the whole vault and stalls the presentation.
            if current.presentingViewController != nil {
                break
            }
            controller = current.parent
        }

        guard let window = view.window, window.windowLevel < .alert else { return }
        apply(style, tint: tint, to: window)
    }

    @MainActor
    private static func apply(_ style: UIUserInterfaceStyle, tint: UIColor, to view: UIView) {
        view.overrideUserInterfaceStyle = style
        view.traitOverrides.userInterfaceStyle = style
        view.tintColor = tint
    }

    @MainActor
    private static func apply(_ style: UIUserInterfaceStyle, tint: UIColor, to controller: UIViewController?) {
        guard let controller else { return }
        controller.overrideUserInterfaceStyle = style
        controller.traitOverrides.userInterfaceStyle = style
        apply(style, tint: tint, to: controller.view)
        for child in controller.children {
            apply(style, tint: tint, to: child)
        }
    }
}

private extension UIView {
    var parentViewController: UIViewController? {
        var responder: UIResponder? = next
        while let current = responder {
            if let viewController = current as? UIViewController {
                return viewController
            }
            responder = current.next
        }
        return nil
    }
}
