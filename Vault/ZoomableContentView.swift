import SwiftUI

/// Pinch-to-zoom, double-tap fill/fit, and pan-when-zoomed for full-screen media.
///
/// Optional `onNext` / `onPrevious` enable horizontal paging at rest (slideshow). Without them,
/// the drag gesture is masked off at 1× so a parent `TabView` can page and swipe-to-dismiss can run.
struct ZoomableContentView<Content: View>: View {
    let contentSize: CGSize
    var accessibilityLabelText: String
    var accessibilityTraits: AccessibilityTraits = .isImage
    var onTap: () -> Void
    var onNext: (() -> Void)? = nil
    var onPrevious: (() -> Void)? = nil
    var nextAccessibilityName: String? = nil
    var previousAccessibilityName: String? = nil
    @Binding var isZoomed: Bool
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    @State private var scale: CGFloat = 1
    @State private var committedScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero
    @State private var containerSize: CGSize = .zero

    private let maxScale: CGFloat = 9
    private let zoomEpsilon: CGFloat = 1.01
    private let fallbackZoomScale: CGFloat = 2

    private var allowsPagingSwipe: Bool {
        onNext != nil && onPrevious != nil
    }

    private var isCurrentlyZoomed: Bool {
        scale > zoomEpsilon
    }

    /// Drag is live while zoomed, or when this view owns horizontal paging. Masked off otherwise
    /// so MediaViewer’s `TabView` and swipe-to-dismiss keep working at 1×.
    private var dragMask: GestureMask {
        (isCurrentlyZoomed || allowsPagingSwipe) ? .gesture : .subviews
    }

    var body: some View {
        GeometryReader { proxy in
            content()
                .scaleEffect(scale)
                .offset(offset)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
                .contentShape(Rectangle())
                .gesture(panOrSwipe(in: proxy.size), including: dragMask)
                .simultaneousGesture(magnify(in: proxy.size))
                .onTapGesture(count: 2) { toggleZoom(in: proxy.size) }
                .onTapGesture { (location: CGPoint) in
                    guard allowsPagingSwipe else {
                        onTap()
                        return
                    }
                    handleSideTap(at: location, in: proxy.size)
                }
                .onAppear { containerSize = proxy.size }
                .onChange(of: proxy.size) { _, newValue in
                    containerSize = newValue
                    resetZoom()
                }
                .onChange(of: isZoomed) { _, zoomed in
                    // Parent clears this when the page becomes inactive.
                    if !zoomed, isCurrentlyZoomed {
                        resetZoom()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabelText)
                .accessibilityValue(isCurrentlyZoomed ? "Zoomed in" : "Fit to screen")
                .accessibilityAddTraits(accessibilityTraits)
                .accessibilityAction(named: isCurrentlyZoomed ? "Zoom out" : "Zoom in") {
                    toggleZoom(in: containerSize)
                }
                .accessibilityAction(named: "Show or hide controls", onTap)
                .modifier(PagingAccessibilityModifier(
                    nextName: nextAccessibilityName,
                    previousName: previousAccessibilityName,
                    onNext: onNext,
                    onPrevious: onPrevious
                ))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    /// Leading and trailing bands page the slideshow. A zoomed item, and the center band, keep the tap.
    private func handleSideTap(at location: CGPoint, in container: CGSize) {
        switch SlideshowSideTap.target(
            x: location.x,
            width: container.width,
            layoutDirection: layoutDirection,
            isZoomed: isCurrentlyZoomed
        ) {
        case .previous:
            onPrevious?()
        case .next:
            onNext?()
        case .toggle:
            onTap()
        }
    }

    /// Panning while zoomed; at rest, optional horizontal swipes between items.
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

                guard let onNext, let onPrevious else { return }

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
                if scale > zoomEpsilon {
                    isZoomed = true
                }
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

        let fill = fillScale(in: container)
        let target = min(max(fill > zoomEpsilon ? fill : fallbackZoomScale, zoomEpsilon), maxScale)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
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

    /// Size the media occupies once aspect-fitted into the container.
    private func fittedSize(in container: CGSize) -> CGSize {
        guard contentSize.width > 0, contentSize.height > 0,
              container.width > 0, container.height > 0 else { return container }

        let contentAspect = contentSize.width / contentSize.height
        let containerAspect = container.width / container.height
        if contentAspect > containerAspect {
            return CGSize(width: container.width, height: container.width / contentAspect)
        }
        return CGSize(width: container.height * contentAspect, height: container.height)
    }

    /// How much scaling is needed to cover the screen with no bars.
    private func fillScale(in container: CGSize) -> CGFloat {
        let fitted = fittedSize(in: container)
        guard fitted.width > 0, fitted.height > 0 else { return fallbackZoomScale }
        return max(container.width / fitted.width, container.height / fitted.height)
    }

    /// Keeps media from being dragged past its own edges.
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

/// Where a slideshow tap lands. Leading is previous, in the current layout direction.
enum SlideshowSideTap {
    enum Target {
        case previous
        case next
        case toggle
    }

    private static let band: CGFloat = 0.3

    static func target(
        x: CGFloat,
        width: CGFloat,
        layoutDirection: LayoutDirection,
        isZoomed: Bool
    ) -> Target {
        guard !isZoomed, width > 0 else { return .toggle }

        let leadingBoundary = width * band
        let trailingBoundary = width * (1 - band)
        let isLeading = layoutDirection == .rightToLeft ? x >= trailingBoundary : x <= leadingBoundary
        let isTrailing = layoutDirection == .rightToLeft ? x <= leadingBoundary : x >= trailingBoundary
        if isLeading { return .previous }
        if isTrailing { return .next }
        return .toggle
    }
}

/// Separates optional paging VoiceOver actions so the main view stays readable.
private struct PagingAccessibilityModifier: ViewModifier {
    let nextName: String?
    let previousName: String?
    let onNext: (() -> Void)?
    let onPrevious: (() -> Void)?

    func body(content: Content) -> some View {
        if let nextName, let onNext, let previousName, let onPrevious {
            content
                .accessibilityAction(named: nextName, onNext)
                .accessibilityAction(named: previousName, onPrevious)
        } else {
            content
        }
    }
}
