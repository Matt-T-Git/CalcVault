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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var scale: CGFloat = 1
    @State private var committedScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero
    @State private var containerSize: CGSize = .zero

    private let maxScale: CGFloat = 5
    private let zoomEpsilon: CGFloat = 1.01

    var body: some View {
        GeometryReader { proxy in
            ProtectedImageView(image: image, contentMode: .scaleAspectFit)
                .aspectRatio(image.size, contentMode: .fit)
                .scaleEffect(scale)
                .offset(offset)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
                .contentShape(Rectangle())
                .gesture(panOrSwipe(in: proxy.size))
                .simultaneousGesture(magnify(in: proxy.size))
                .onTapGesture(count: 2) { toggleZoom(in: proxy.size) }
                .onTapGesture(perform: onTap)
                .onAppear { containerSize = proxy.size }
                .onChange(of: proxy.size) { _, newValue in
                    containerSize = newValue
                    resetZoom()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Photo, \(accessibilityTitle)")
                .accessibilityValue(isCurrentlyZoomed ? "Zoomed in" : "Fit to screen")
                .accessibilityAddTraits(.isImage)
                .accessibilityAction(named: isCurrentlyZoomed ? "Zoom out" : "Zoom in") {
                    toggleZoom(in: containerSize)
                }
                .accessibilityAction(named: "Next photo") {
                    onNext()
                }
                .accessibilityAction(named: "Previous photo") {
                    onPrevious()
                }
                .accessibilityAction(named: "Show or hide controls") {
                    onTap()
                }
        }
    }

    /// Panning takes over once zoomed in; at rest the same drag pages between photos.
    private func panOrSwipe(in container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard isCurrentlyZoomed else { return }
                offset = CGSize(
                    width: committedOffset.width + value.translation.width,
                    height: committedOffset.height + value.translation.height
                )
            }
            .onEnded { value in
                if isCurrentlyZoomed {
                    let clamped = clampOffset(offset, in: container)
                    committedOffset = clamped
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        offset = clamped
                    }
                    return
                }

                let horizontal = value.translation.width
                guard abs(horizontal) > abs(value.translation.height), abs(horizontal) > 50 else {
                    return
                }
                if horizontal < 0 {
                    onNext()
                } else {
                    onPrevious()
                }
            }
    }

    private func magnify(in container: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(max(committedScale * value.magnification, 1), maxScale)
            }
            .onEnded { _ in
                committedScale = scale
                if scale <= zoomEpsilon {
                    resetZoom()
                } else {
                    let clamped = clampOffset(offset, in: container)
                    committedOffset = clamped
                    offset = clamped
                    isZoomed = true
                }
            }
    }

    private func toggleZoom(in container: CGSize) {
        if isCurrentlyZoomed {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                scale = 1
                offset = .zero
            }
            committedScale = 1
            committedOffset = .zero
            isZoomed = false
            return
        }

        let target = min(max(fillScale(in: container), zoomEpsilon), maxScale)
        withAnimation(.easeInOut(duration: 0.25)) {
            scale = target
            offset = .zero
        }
        committedScale = target
        committedOffset = .zero
        isZoomed = true
    }

    private func resetZoom() {
        scale = 1
        committedScale = 1
        offset = .zero
        committedOffset = .zero
        isZoomed = false
    }

    private var isCurrentlyZoomed: Bool {
        scale > zoomEpsilon
    }

    /// Size the photo actually occupies once aspect-fitted into the container.
    private func fittedSize(in container: CGSize) -> CGSize {
        guard image.size.width > 0, image.size.height > 0,
              container.width > 0, container.height > 0 else { return container }

        let imageAspect = image.size.width / image.size.height
        let containerAspect = container.width / container.height
        if imageAspect > containerAspect {
            return CGSize(width: container.width, height: container.width / imageAspect)
        }
        return CGSize(width: container.height * imageAspect, height: container.height)
    }

    /// How much scaling is needed to cover the screen with no bars.
    private func fillScale(in container: CGSize) -> CGFloat {
        let fitted = fittedSize(in: container)
        guard fitted.width > 0, fitted.height > 0 else { return 1 }
        return max(container.width / fitted.width, container.height / fitted.height)
    }

    /// Keeps the photo from being dragged past its own edges.
    private func clampOffset(_ proposed: CGSize, in container: CGSize) -> CGSize {
        let fitted = fittedSize(in: container)
        let scaledWidth = fitted.width * scale
        let scaledHeight = fitted.height * scale
        let maxX = max((scaledWidth - container.width) / 2, 0)
        let maxY = max((scaledHeight - container.height) / 2, 0)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }
}
