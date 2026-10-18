import AVKit
import SwiftUI
import UIKit

/// System AirPlay route button. A custom glyph is not a supported route picker.
struct AirPlayRouteButton: UIViewRepresentable {
    var activeTint: Color

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.tintColor = .white
        picker.activeTintColor = UIColor(activeTint)
        picker.accessibilityLabel = String(localized: "AirPlay")
        picker.accessibilityIdentifier = "media.airPlay"
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        picker.activeTintColor = UIColor(activeTint)
    }
}
