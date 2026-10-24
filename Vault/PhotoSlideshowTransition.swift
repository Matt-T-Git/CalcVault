import Foundation

/// How a photo slideshow moves from one image to the next.
enum PhotoSlideshowTransition: String, Codable, Sendable, CaseIterable, Identifiable {
    case cut
    case fade
    case slowZoom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cut: String(localized: "Cut")
        case .fade: String(localized: "Fade")
        case .slowZoom: String(localized: "Slow zoom")
        }
    }
}
