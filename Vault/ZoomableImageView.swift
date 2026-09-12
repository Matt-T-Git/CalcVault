import SwiftUI

/// Full-screen photo with pinch zoom, panning and horizontal swipes between items.
///
/// Aspect-fit always leaves bars around a photo whose shape differs from the screen, so pinching
/// out — or a double tap — scales it up to cover the screen entirely.
struct ZoomableImageView: View {
    let image: UIImage
    var accessibilityTitle: String = "Photo"
    var onTap: () -> Void
    var onNext: () -> Void
    var onPrevious: () -> Void
    /// Lets the slideshow hold its auto-advance while a photo is being inspected.
    @Binding var isZoomed: Bool

    var body: some View {
        ZoomableContentView(
            contentSize: image.size,
            accessibilityLabelText: "Photo, \(accessibilityTitle)",
            onTap: onTap,
            onNext: onNext,
            onPrevious: onPrevious,
            nextAccessibilityName: "Next photo",
            previousAccessibilityName: "Previous photo",
            isZoomed: $isZoomed
        ) {
            ProtectedImageView(image: image, contentMode: .scaleAspectFit)
                .aspectRatio(image.size, contentMode: .fit)
        }
    }
}
