import SwiftUI
import AVFoundation

/// Bare `AVPlayerLayer` host.
///
/// The media viewer uses `ProtectedVideoLayerView` instead. Picture in Picture attaches there
/// when the setting is on. AVKit's player controller is avoided because its gestures compete
/// with tap-to-hide chrome and paging between items.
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
