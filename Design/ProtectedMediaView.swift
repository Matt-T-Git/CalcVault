import AVFoundation
import PDFKit
import SwiftUI
import UIKit

/// Uses the secure rendering canvas created by `UITextField.isSecureTextEntry`.
///
/// iOS omits this canvas from screenshots, recordings, AirPlay, and app-switcher captures.
/// Apple does not provide a public screenshot-blocking API, so this behavior is deliberately
/// isolated here and falls back to normal rendering if the canvas changes in a future iOS.
final class SecureCanvasView<Content: UIView>: UIView {
    let content: Content

    private let secureField = UITextField()
    private var secureCanvas: UIView?

    init(content: Content, allowsInteraction: Bool = false) {
        self.content = content
        super.init(frame: .zero)

        clipsToBounds = true
        isUserInteractionEnabled = allowsInteraction

        secureField.isUserInteractionEnabled = allowsInteraction
        secureField.backgroundColor = .clear
        secureField.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        secureField.layoutIfNeeded()

        if let canvas = secureField.subviews.first(where: {
            NSStringFromClass(type(of: $0)).contains("CanvasView")
        }) ?? secureField.subviews.first {
            secureCanvas = canvas
            canvas.removeFromSuperview()
            canvas.isUserInteractionEnabled = allowsInteraction
            content.isUserInteractionEnabled = allowsInteraction
            addSubview(canvas)
            canvas.addSubview(content)

            // UIKit marks this canvas secure when the field changes mode. The canvas remains
            // protected after being moved into our hierarchy.
            DispatchQueue.main.async { [weak self] in
                self?.secureField.isSecureTextEntry = false
                self?.secureField.isSecureTextEntry = true
            }
        } else {
            // Future-iOS fallback: the app remains usable and the recording overlay still applies.
            addSubview(content)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        secureCanvas?.frame = bounds
        content.frame = bounds
    }
}

/// Image rendering that becomes non-capturable when the setting is enabled.
struct ProtectedImageView: View {
    @Environment(AppSession.self) private var session

    let image: UIImage
    var contentMode: UIView.ContentMode

    var body: some View {
        Group {
            if session.screenCaptureProtectionEnabled {
                SecureImageRepresentable(image: image, contentMode: contentMode)
            } else {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode == .scaleAspectFill ? .fill : .fit)
            }
        }
    }
}

private struct SecureImageRepresentable: UIViewRepresentable {
    let image: UIImage
    let contentMode: UIView.ContentMode

    func makeUIView(context: Context) -> SecureCanvasView<UIImageView> {
        let imageView = UIImageView()
        imageView.clipsToBounds = true
        let host = SecureCanvasView(content: imageView)
        updateUIView(host, context: context)
        return host
    }

    func updateUIView(_ host: SecureCanvasView<UIImageView>, context: Context) {
        host.content.image = image
        host.content.contentMode = contentMode
    }
}

/// Bare `AVPlayerLayer` host that can use the same non-capturable secure canvas.
///
/// Picture in Picture reads the layer, which the secure canvas blocks, so that canvas is
/// skipped only while Picture in Picture is allowed for this video.
struct ProtectedVideoLayerView: View {
    @Environment(AppSession.self) private var session
    let player: AVPlayer
    var videoGravity: AVLayerVideoGravity = .resizeAspect
    var allowsPictureInPicture = false
    var pictureInPicture: VaultPictureInPictureController?

    private var protectsCanvas: Bool {
        session.screenCaptureProtectionEnabled && !allowsPictureInPicture
    }

    var body: some View {
        VideoLayerRepresentable(
            player: player,
            protected: protectsCanvas,
            videoGravity: videoGravity,
            pictureInPicture: allowsPictureInPicture ? pictureInPicture : nil,
            autoStartPictureInPicture: allowsPictureInPicture && session.autoPictureInPictureEnabled
        )
        .id(protectsCanvas)
    }
}

private struct VideoLayerRepresentable: UIViewRepresentable {
    let player: AVPlayer
    let protected: Bool
    let videoGravity: AVLayerVideoGravity
    let pictureInPicture: VaultPictureInPictureController?
    let autoStartPictureInPicture: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        // Returning from Picture in Picture: the layer it has been playing from already has
        // frames, and it is the frame AVKit animates the window back into. A new layer would
        // show black until its first frame, with the window shrinking into the parked view.
        if !protected,
           let pictureInPicture,
           let reused = pictureInPicture.retainedView(for: player) as? PlayerLayerHostView {
            pictureInPicture.claimRetainedView(reused)
            reused.playerLayer.videoGravity = videoGravity
            return reused
        }
        return makeHost(protected: protected)
    }

    func updateUIView(_ view: UIView, context: Context) {
        let host = playerHost(in: view)
        let layer = host?.playerLayer
        layer?.player = player
        layer?.videoGravity = videoGravity
        syncPictureInPicture(view: host ?? view, layer: layer, context: context)
    }

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        MainActor.assumeIsolated {
            coordinator.releasePictureInPicture()
        }
    }

    private func syncPictureInPicture(view: UIView, layer: AVPlayerLayer?, context: Context) {
        guard let pictureInPicture, let layer else {
            context.coordinator.releasePictureInPicture()
            return
        }
        let host = playerHost(in: view) ?? view
        context.coordinator.pictureInPicture = pictureInPicture
        context.coordinator.layer = layer
        pictureInPicture.attach(to: layer, hostedBy: host, autoStartEnabled: autoStartPictureInPicture)
    }

    private func makeHost(protected: Bool) -> UIView {
        let playerView = PlayerLayerHostView()
        playerView.backgroundColor = .black
        playerView.playerLayer.player = player
        playerView.playerLayer.videoGravity = videoGravity

        if protected {
            return SecureCanvasView(content: playerView)
        }
        return playerView
    }

    private func playerHost(in view: UIView) -> PlayerLayerHostView? {
        if let playerView = view as? PlayerLayerHostView {
            return playerView
        }
        return (view as? SecureCanvasView<PlayerLayerHostView>)?.content
    }

    final class Coordinator {
        var pictureInPicture: VaultPictureInPictureController?
        weak var layer: AVPlayerLayer?

        @MainActor
        func releasePictureInPicture() {
            if let pictureInPicture, let layer {
                pictureInPicture.detach(from: layer)
            }
            pictureInPicture = nil
            layer = nil
        }
    }
}

private final class PlayerLayerHostView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}

/// Identifies one request to move a document to its top or bottom edge.
struct DocumentScrollToken: Equatable {
    var id: UUID
    var edge: VerticalEdge
}

struct ProtectedPDFView: View {
    @Environment(AppSession.self) private var session
    let url: URL
    var scrollToken: DocumentScrollToken? = nil

    var body: some View {
        PDFRepresentable(
            url: url,
            protected: session.screenCaptureProtectionEnabled,
            scrollToken: scrollToken
        )
        .id(session.screenCaptureProtectionEnabled)
    }
}

private struct PDFRepresentable: UIViewRepresentable {
    let url: URL
    let protected: Bool
    let scrollToken: DocumentScrollToken?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.backgroundColor = .black
        pdfView.document = PDFDocument(url: url)
        return protected
            ? SecureCanvasView(content: pdfView, allowsInteraction: true)
            : pdfView
    }

    func updateUIView(_ view: UIView, context: Context) {
        let pdfView = (view as? PDFView)
            ?? (view as? SecureCanvasView<PDFView>)?.content
        if pdfView?.document?.documentURL != url {
            pdfView?.document = PDFDocument(url: url)
        }
        guard let pdfView, let scrollToken, scrollToken.id != context.coordinator.appliedScrollID else { return }
        pdfView.layoutIfNeeded()
        guard pdfView.bounds.height > 0 else { return }
        context.coordinator.appliedScrollID = scrollToken.id
        let animated = !context.environment.accessibilityReduceMotion
        jump(pdfView, to: scrollToken.edge, animated: animated)
    }

    final class Coordinator {
        var appliedScrollID: UUID?
    }
}

struct ProtectedTextView: View {
    @Environment(AppSession.self) private var session
    let text: String
    var scrollToken: DocumentScrollToken? = nil
    var isEditable = false
    var onTextChange: ((String) -> Void)? = nil

    var body: some View {
        TextRepresentable(
            text: text,
            protected: session.screenCaptureProtectionEnabled,
            scrollToken: scrollToken,
            isEditable: isEditable,
            onTextChange: onTextChange
        )
        .id(session.screenCaptureProtectionEnabled)
    }
}

private struct TextRepresentable: UIViewRepresentable {
    let text: String
    let protected: Bool
    let scrollToken: DocumentScrollToken?
    var isEditable = false
    var onTextChange: ((String) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onTextChange: onTextChange)
    }

    func makeUIView(context: Context) -> UIView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.backgroundColor = .black
        textView.textColor = .white
        textView.adjustsFontForContentSizeCategory = true
        textView.font = UIFont.monospacedSystemFont(
            ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize,
            weight: .regular
        )
        textView.textContainerInset = UIEdgeInsets(top: 24, left: 18, bottom: 96, right: 18)
        textView.text = text
        context.coordinator.rendered = text
        return protected
            ? SecureCanvasView(content: textView, allowsInteraction: true)
            : textView
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onTextChange = onTextChange
        let textView = (view as? UITextView)
            ?? (view as? SecureCanvasView<UITextView>)?.content
        textView?.isEditable = isEditable
        if textView?.text != text, context.coordinator.rendered != text, textView?.isFirstResponder != true {
            context.coordinator.isApplying = true
            textView?.text = text
            context.coordinator.rendered = text
            context.coordinator.isApplying = false
        }
        guard let textView, let scrollToken, scrollToken.id != context.coordinator.appliedScrollID else { return }
        textView.layoutIfNeeded()
        guard textView.bounds.height > 0 else { return }
        context.coordinator.appliedScrollID = scrollToken.id
        let animated = !context.environment.accessibilityReduceMotion
        jump(textView, to: scrollToken.edge, animated: animated)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var appliedScrollID: UUID?
        var rendered: String?
        var isApplying = false
        var onTextChange: ((String) -> Void)?

        init(onTextChange: ((String) -> Void)?) {
            self.onTextChange = onTextChange
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isApplying else { return }
            rendered = textView.text
            onTextChange?(textView.text)
        }
    }
}

/// PDF page space starts at the bottom-left, so the top of a page is `maxY`.
@MainActor
private func jump(_ pdfView: PDFView, to edge: VerticalEdge, animated: Bool) {
    guard let document = pdfView.document, document.pageCount > 0 else { return }
    let index = edge == .top ? 0 : document.pageCount - 1
    guard let page = document.page(at: index) else { return }
    let bounds = page.bounds(for: pdfView.displayBox)
    let rect = CGRect(
        x: bounds.minX,
        y: edge == .top ? bounds.maxY - 1 : bounds.minY,
        width: max(bounds.width, 1),
        height: 1
    )
    let wereEnabled = UIView.areAnimationsEnabled
    if !animated {
        UIView.setAnimationsEnabled(false)
    }
    pdfView.go(to: rect, on: page)
    if !animated {
        UIView.setAnimationsEnabled(wereEnabled)
    }
}

@MainActor
private func jump(_ textView: UITextView, to edge: VerticalEdge, animated: Bool) {
    let top = -textView.adjustedContentInset.top
    let y: CGFloat
    if edge == .top {
        y = top
    } else {
        let bottom = textView.contentSize.height - textView.bounds.height + textView.adjustedContentInset.bottom
        y = max(top, bottom)
    }
    textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: y), animated: animated)
}
