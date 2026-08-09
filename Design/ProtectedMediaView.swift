import AVFoundation
import SwiftUI
import UIKit

/// Uses the secure rendering canvas created by `UITextField.isSecureTextEntry`.
///
/// iOS omits this canvas from screenshots, recordings, AirPlay, and app-switcher captures.
/// Apple does not provide a public screenshot-blocking API, so this behavior is deliberately
/// isolated here and falls back to normal rendering if the canvas changes in a future iOS.
private final class SecureCanvasView<Content: UIView>: UIView {
    let content: Content

    private let secureField = UITextField()
    private var secureCanvas: UIView?

    init(content: Content) {
        self.content = content
        super.init(frame: .zero)

        clipsToBounds = true
        isUserInteractionEnabled = false

        secureField.isUserInteractionEnabled = false
        secureField.backgroundColor = .clear
        secureField.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        secureField.layoutIfNeeded()

        if let canvas = secureField.subviews.first(where: {
            NSStringFromClass(type(of: $0)).contains("CanvasView")
        }) ?? secureField.subviews.first {
            secureCanvas = canvas
            canvas.removeFromSuperview()
            canvas.isUserInteractionEnabled = false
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
struct ProtectedVideoLayerView: View {
    @Environment(AppSession.self) private var session
    let player: AVPlayer

    var body: some View {
        VideoLayerRepresentable(
            player: player,
            protected: session.screenCaptureProtectionEnabled
        )
        .id(session.screenCaptureProtectionEnabled)
    }
}

private struct VideoLayerRepresentable: UIViewRepresentable {
    let player: AVPlayer
    let protected: Bool

    func makeUIView(context: Context) -> UIView {
        makeHost(protected: protected)
    }

    func updateUIView(_ view: UIView, context: Context) {
        playerHost(in: view)?.playerLayer.player = player
    }

    private func makeHost(protected: Bool) -> UIView {
        let playerView = PlayerLayerHostView()
        playerView.backgroundColor = .black
        playerView.playerLayer.player = player
        playerView.playerLayer.videoGravity = .resizeAspect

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
}

private final class PlayerLayerHostView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}
