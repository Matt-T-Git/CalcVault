import AVFoundation

/// Activates a foreground-only playback session while an audio page is visible.
///
/// Lock-screen Now Playing and background audio are intentionally omitted: those
/// would show Calc playing media after the vault is hidden.
enum VaultForegroundAudioSession {
    @MainActor
    static func activate() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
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
