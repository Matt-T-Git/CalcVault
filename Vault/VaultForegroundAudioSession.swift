import AVFoundation

/// Activates a playback session while vault audio, or video that may leave the app, is visible.
///
/// Lock-screen Now Playing is intentionally omitted: that would show Calc playing media after
/// the vault is hidden. Video uses movie playback so Picture in Picture can continue.
///
/// Activation goes through the asynchronous session API. The synchronous calls block the main
/// thread and are what Xcode flags on `setActive` and on `setCategory` while a session is live.
@MainActor
enum VaultForegroundAudioSession {
    private static var appliedVideoMode: Bool?
    private static var isSessionActive = false

    static func activate(forVideo: Bool = false) {
        let session = AVAudioSession.sharedInstance()
        if appliedVideoMode != forVideo {
            applyCategory(session, forVideo: forVideo)
            appliedVideoMode = forVideo
            isSessionActive = false
        }
        guard !isSessionActive else { return }
        isSessionActive = true
        turnOn()
    }

    static func deactivate() {
        guard !VaultPictureInPictureController.shared.holdsPlayback else { return }
        guard isSessionActive else { return }
        isSessionActive = false
        appliedVideoMode = nil
        turnOff()
    }

    private static func applyCategory(_ session: AVAudioSession, forVideo: Bool) {
        do {
            try session.setCategory(
                .playback,
                mode: forVideo ? .moviePlayback : .default,
                options: []
            )
        } catch {
            // Playback can still work on the default session; failing here must not crash.
        }
    }

    /// The completion runs on AVAudioSession's queue, not the main actor.
    /// A closure formed in `activate` would be main-actor isolated and trap when Picture in Picture starts.
    private nonisolated static func turnOn() {
        let session = AVAudioSession.sharedInstance()
        if #available(iOS 27.0, *) {
            session.activate(options: []) { _, _ in }
        } else {
            try? session.setActive(true)
        }
    }

    private nonisolated static func turnOff() {
        let session = AVAudioSession.sharedInstance()
        if #available(iOS 27.0, *) {
            session.deactivate(options: .notifyOthersOnDeactivation) { _, _ in }
        } else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
