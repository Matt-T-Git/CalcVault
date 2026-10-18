import AVFoundation

/// Activates a playback session while vault audio, or video that may leave the app, is visible.
///
/// Lock-screen Now Playing is intentionally omitted: that would show Calc playing media after
/// the vault is hidden. Video uses movie playback so Picture in Picture can continue.
enum VaultForegroundAudioSession {
    @MainActor
    static func activate(forVideo: Bool = false) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playback,
                mode: forVideo ? .moviePlayback : .default,
                options: []
            )
            try session.setActive(true)
        } catch {
            // Playback can still work on the default session; failing here must not crash.
        }
    }

    @MainActor
    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
