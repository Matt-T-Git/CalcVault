import AVFoundation
import AVKit
import Observation

/// Owns the system Picture in Picture controller for the active video layer.
///
/// Automatic start is separate from the button. Leaving the app starts Picture in Picture
/// only when that setting is on. A window the user already opened keeps playing either way.
/// Delegate callbacks arrive on the main thread; state is read from the main actor.
@MainActor
@Observable
final class VaultPictureInPictureController: NSObject, AVPictureInPictureControllerDelegate {
    static let isSupported = AVPictureInPictureController.isPictureInPictureSupported()

    @MainActor private(set) var isActive = false
    /// Set when Picture in Picture stops without restoring the inline video, such as closing
    /// the window while Memory is in the background.
    @MainActor private(set) var shouldPauseInline = false

    @MainActor private var controller: AVPictureInPictureController?
    @MainActor private weak var attachedLayer: AVPlayerLayer?
    @MainActor private var autoStartEnabled = false
    @MainActor private var isRestoringInline = false

    @MainActor
    func attach(to layer: AVPlayerLayer, autoStartEnabled: Bool) {
        self.autoStartEnabled = autoStartEnabled
        guard Self.isSupported else { return }
        if attachedLayer === layer, let controller {
            controller.canStartPictureInPictureAutomaticallyFromInline = autoStartEnabled
            return
        }

        if attachedLayer != nil {
            controller?.stopPictureInPicture()
            controller?.delegate = nil
            isActive = false
        }

        let source = AVPictureInPictureController.ContentSource(playerLayer: layer)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = autoStartEnabled
        self.controller = controller
        attachedLayer = layer
    }

    /// Detaches only when this controller is still bound to `layer`, so a page that is
    /// scrolling away cannot tear down the page that just took over.
    @MainActor
    func detach(from layer: AVPlayerLayer) {
        guard attachedLayer === layer else { return }
        controller?.stopPictureInPicture()
        controller?.delegate = nil
        controller = nil
        attachedLayer = nil
        isActive = false
    }

    @MainActor
    func toggle() {
        guard let controller else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else if controller.isPictureInPicturePossible {
            controller.startPictureInPicture()
        }
    }

    @MainActor
    func stop() {
        guard controller?.isPictureInPictureActive == true else { return }
        controller?.stopPictureInPicture()
    }

    /// Returns true when the current video should keep playing after the app is obscured.
    /// Starts Picture in Picture when automatic start is allowed and a window is not already open.
    @MainActor
    func continuePlaybackWhenObscured() -> Bool {
        let active = controller?.isPictureInPictureActive == true
        let keep = VaultVideoOutput.continuesWhenObscured(
            isPictureInPictureActive: active,
            autoPictureInPictureEnabled: autoStartEnabled,
            canStartPictureInPicture: controller?.isPictureInPicturePossible == true
        )
        if keep, !active {
            controller?.startPictureInPicture()
        }
        return keep
    }

    @MainActor
    func clearPauseRequest() {
        shouldPauseInline = false
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        MainActor.assumeIsolated {
            isActive = true
            shouldPauseInline = false
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        _ = error
        MainActor.assumeIsolated {
            isActive = false
            shouldPauseInline = true
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated {
            isRestoringInline = true
        }
        completionHandler(true)
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        MainActor.assumeIsolated {
            isActive = false
            if isRestoringInline {
                isRestoringInline = false
                return
            }
            shouldPauseInline = true
        }
    }
}
