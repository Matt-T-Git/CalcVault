import AVFoundation
import AVKit
import Observation
import UIKit

/// Owns the system Picture in Picture controller for the active video layer.
///
/// The viewer does not own this object. Locking Memory destroys that view, and Picture in
/// Picture has to keep the same player, layer, and plaintext file until the window closes.
/// Delegate callbacks arrive on the main thread.
@MainActor
@Observable
final class VaultPictureInPictureController: NSObject, AVPictureInPictureControllerDelegate {
    static let shared = VaultPictureInPictureController()
    static let isSupported = AVPictureInPictureController.isPictureInPictureSupported()

    @MainActor private(set) static var presence: VaultVideoOutput.PictureInPicturePresence = .inactive
    /// Plaintext files Picture in Picture is still reading. Lock wipes every other temp file.
    @MainActor private(set) static var retainedFileURLs: Set<URL> = []
    @MainActor private static var inlineFileURL: URL?

    @MainActor static var filesToKeep: Set<URL> {
        var urls = retainedFileURLs
        if VaultVideoOutput.shouldPreservePlayback(pictureInPicturePresence: presence),
           let inlineFileURL {
            urls.insert(inlineFileURL)
        }
        return urls
    }

    @MainActor private(set) var isActive = false
    /// Set when Picture in Picture stops without restoring the inline video.
    @MainActor private(set) var shouldPauseInline = false

    @MainActor private var controller: AVPictureInPictureController?
    @MainActor private weak var attachedLayer: AVPlayerLayer?
    @MainActor private weak var attachedView: UIView?
    @MainActor private var autoStartEnabled = false
    @MainActor private var isRestoringInline = false
    @MainActor private var retainedView: UIView?
    @MainActor private var retainedPlayer: AVPlayer?
    @MainActor private var retainedTempURL: URL?
    @MainActor private var hostWindow: UIWindow?

    private override init() {
        super.init()
    }

    var holdsPlayback: Bool {
        VaultVideoOutput.shouldPreservePlayback(pictureInPicturePresence: Self.presence)
    }

    func owns(_ player: AVPlayer) -> Bool {
        if retainedPlayer === player { return true }
        let layerPlayer = (attachedView?.layer as? AVPlayerLayer)?.player
        return layerPlayer === player && holdsPlayback
    }

    @MainActor
    func noteInlineFile(_ url: URL?) {
        Self.inlineFileURL = url
    }

    @MainActor
    func attach(to layer: AVPlayerLayer, hostedBy view: UIView, autoStartEnabled: Bool) {
        self.autoStartEnabled = autoStartEnabled
        guard Self.isSupported else { return }
        if attachedLayer === layer, let controller {
            attachedView = view
            controller.canStartPictureInPictureAutomaticallyFromInline = autoStartEnabled
            return
        }

        if attachedLayer != nil {
            let previous = controller
            releaseRetainedPlayback()
            previous?.stopPictureInPicture()
        }

        let source = AVPictureInPictureController.ContentSource(playerLayer: layer)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = autoStartEnabled
        self.controller = controller
        attachedLayer = layer
        attachedView = view
    }

    /// Detaches only when this controller is still bound to `layer`, and only when Picture
    /// in Picture is not keeping that layer alive outside the viewer.
    @MainActor
    func detach(from layer: AVPlayerLayer) {
        guard attachedLayer === layer else { return }
        if holdsPlayback {
            adoptIfHolding(player: layer.player, fileURL: retainedTempURL)
            if let retainedView, retainedView.superview == nil {
                park(retainedView)
            }
            return
        }
        controller?.stopPictureInPicture()
        controller?.delegate = nil
        controller = nil
        attachedLayer = nil
        attachedView = nil
        isActive = false
        clearPresence()
    }

    @MainActor
    func toggle() {
        guard let controller else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else if controller.isPictureInPicturePossible {
            beginInAppStart()
            controller.startPictureInPicture()
        }
    }

    @MainActor
    func stop() {
        guard controller?.isPictureInPictureActive == true || holdsPlayback else { return }
        controller?.stopPictureInPicture()
    }

    /// True when the obscured player should keep running. Automatic start is left to the
    /// system. Calling start from the inactive pulse races that transition and cancels it.
    @MainActor
    func continuePlaybackWhenObscured() -> Bool {
        !VaultVideoOutput.shouldPauseWhenObscured(
            pictureInPicturePresence: Self.presence,
            autoPictureInPictureEnabled: autoStartEnabled,
            canStartPictureInPicture: controller?.isPictureInPicturePossible == true
        )
    }

    /// Keeps the player and its plaintext file when the viewer is about to disappear.
    /// Returns true when the caller must not pause, replace the item, or delete the file.
    @discardableResult
    @MainActor
    func adoptIfHolding(player: AVPlayer?, fileURL: URL?) -> Bool {
        guard holdsPlayback else { return false }
        if let player, !owns(player) { return false }
        if player == nil, retainedPlayer == nil, retainedView == nil, attachedView == nil {
            return false
        }
        if let fileURL {
            retainedTempURL = fileURL
            Self.retainedFileURLs = [fileURL]
        }
        if retainedPlayer == nil {
            retainedPlayer = player ?? (attachedView?.layer as? AVPlayerLayer)?.player
        }
        if retainedView == nil, let view = attachedView {
            park(view)
            retainedView = view
        }
        if Self.presence != .heldOutsideViewer {
            Self.presence = .heldOutsideViewer
        }
        return true
    }

    /// Panic and a lock that is not preserving playback. Picture in Picture ends first,
    /// then the plaintext file can be removed with the rest.
    @MainActor
    static func stopForSecurity() {
        shared.stopForSecurity()
    }

    @MainActor
    func clearPauseRequest() {
        shouldPauseInline = false
    }

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.noteWillStart()
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.noteDidStart()
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            self.noteFailedToStart()
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        let viewerIsStillUp = MainActor.assumeIsolated { () -> Bool in
            let viewerIsStillUp = retainedView == nil && attachedView != nil
            isRestoringInline = viewerIsStillUp
            return viewerIsStillUp
        }
        completionHandler(viewerIsStillUp)
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.noteDidStop()
        }
    }

    /// AVKit delivers these callbacks on a queue that is not the main actor.
    /// `MainActor.assumeIsolated` traps there the moment Picture in Picture starts.
    @MainActor
    private func noteWillStart() {
        if Self.presence == .inactive {
            beginInAppStart()
        }
        resumeAttachedPlayer()
    }

    @MainActor
    private func noteDidStart() {
        isActive = true
        shouldPauseInline = false
        if Self.presence == .startingInApp || Self.presence == .inactive {
            Self.presence = .activeInApp
        }
        resumeAttachedPlayer()
    }

    @MainActor
    private func noteFailedToStart() {
        isActive = false
        isRestoringInline = false
        if retainedView == nil {
            clearPresence()
            shouldPauseInline = false
        } else {
            releaseRetainedPlayback()
        }
        SnapshotShield.shared.refreshCover()
    }

    @MainActor
    private func noteDidStop() {
        isActive = false
        let restoring = isRestoringInline
        isRestoringInline = false
        if restoring {
            Self.presence = .inactive
            clearPresence()
            resumeAttachedPlayer()
            return
        }
        if retainedView != nil {
            releaseRetainedPlayback()
            return
        }
        clearPresence()
        shouldPauseInline = true
    }

    /// The scene is active again, so the start pulse is over. Later interruptions may cover Memory.
    @MainActor
    func noteSceneActive() {
        guard isActive, Self.presence == .startingInApp else { return }
        Self.presence = .activeInApp
    }

    @MainActor
    private func beginInAppStart() {
        Self.presence = .startingInApp
        if let inlineFileURL = Self.inlineFileURL {
            retainedTempURL = inlineFileURL
            Self.retainedFileURLs = [inlineFileURL]
        }
        resumeAttachedPlayer()
        SnapshotShield.shared.refreshCover()
        armStartTimeout()
    }

    /// AVPlayer pauses itself when the scene resigns during the Picture in Picture handoff.
    @MainActor
    private func resumeAttachedPlayer() {
        let player = retainedPlayer ?? (attachedView?.layer as? AVPlayerLayer)?.player
        guard let player, player.rate == 0 else { return }
        player.play()
    }

    /// A start that never calls back must not leave the lock cover off or the plaintext file exempt.
    @MainActor
    private func armStartTimeout() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard Self.presence == .startingInApp, !isActive else { return }
            guard UIApplication.shared.applicationState == .active else { return }
            guard controller?.isPictureInPictureActive != true else { return }
            clearPresence()
            SnapshotShield.shared.refreshCover()
        }
    }

    @MainActor
    private func stopForSecurity() {
        let activeController = controller
        clearPresence()
        isActive = false
        isRestoringInline = false
        shouldPauseInline = false
        activeController?.stopPictureInPicture()
        releaseRetainedPlayback()
    }

    @MainActor
    private func clearPresence() {
        Self.presence = .inactive
        Self.retainedFileURLs = []
        Self.inlineFileURL = nil
        retainedTempURL = nil
    }

    @MainActor
    private func park(_ view: UIView) {
        guard let window = ensureHostWindow() else { return }
        if view.superview !== window {
            view.removeFromSuperview()
            window.addSubview(view)
        }
        view.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        window.isHidden = false
    }

    @MainActor
    private func ensureHostWindow() -> UIWindow? {
        if let hostWindow, hostWindow.windowScene != nil {
            return hostWindow
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState != .unattached }) ?? scenes.first else {
            return nil
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal - 1
        window.isUserInteractionEnabled = false
        window.backgroundColor = .clear
        let root = UIViewController()
        root.view.backgroundColor = .clear
        window.rootViewController = root
        hostWindow = window
        return window
    }

    @MainActor
    private func releaseRetainedPlayback() {
        retainedPlayer?.pause()
        retainedPlayer?.replaceCurrentItem(with: nil)
        let url = retainedTempURL
        retainedPlayer = nil
        retainedView?.removeFromSuperview()
        retainedView = nil
        hostWindow?.isHidden = true
        controller?.delegate = nil
        controller = nil
        attachedLayer = nil
        attachedView = nil
        isActive = false
        clearPresence()
        if let url {
            Task { await VaultTemporaryFiles.shared.remove(url) }
        }
        VaultForegroundAudioSession.deactivate()
    }
}
