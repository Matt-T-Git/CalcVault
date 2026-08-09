import SwiftUI
import AVFoundation

/// Bare `AVPlayerLayer` host used instead of `AVPlayerViewController`.
///
/// AVKit brings its own gesture and control layer, which competes with tap-to-hide-chrome and
/// with paging between items. Owning the layer keeps every gesture ours, and makes Picture in
/// Picture impossible rather than merely disabled — vault video can never leave the app.
struct VideoLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerHostView {
        let view = PlayerLayerHostView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: PlayerLayerHostView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }

    final class PlayerLayerHostView: UIView {
        override class var layerClass: AnyClass {
            AVPlayerLayer.self
        }

        var playerLayer: AVPlayerLayer {
            layer as! AVPlayerLayer
        }
    }
}
