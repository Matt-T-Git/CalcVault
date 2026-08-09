import SwiftUI
import AVKit

/// `VideoPlayer` swallows taps into AVKit's own control layer, so immersive mode needs a
/// recognizer that runs alongside AVKit's rather than instead of it.
///
/// Picture in Picture and Now Playing are deliberately disabled: both would surface vault
/// media outside the app.
struct TappableVideoPlayer: UIViewControllerRepresentable {
    let player: AVPlayer
    var showsControls: Bool
    var onTap: () -> Void

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = showsControls
        controller.videoGravity = .resizeAspect
        controller.allowsPictureInPicturePlayback = false
        controller.updatesNowPlayingInfoCenter = false
        controller.canStartPictureInPictureAutomaticallyFromInline = false

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap)
        )
        tap.delegate = context.coordinator
        tap.cancelsTouchesInView = false
        controller.view.addGestureRecognizer(tap)

        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        context.coordinator.onTap = onTap
        if controller.player !== player {
            controller.player = player
        }
        if controller.showsPlaybackControls != showsControls {
            controller.showsPlaybackControls = showsControls
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onTap: onTap)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTap: () -> Void

        init(onTap: @escaping () -> Void) {
            self.onTap = onTap
        }

        @objc func handleTap() {
            onTap()
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
