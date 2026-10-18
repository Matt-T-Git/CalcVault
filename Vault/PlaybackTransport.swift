import AVFoundation
import Observation

/// Skip lengths that have a matching SF Symbol, so the glyph can never disagree with the seek.
enum SkipInterval: Int {
    case five = 5
    case ten = 10
    case fifteen = 15
    case thirty = 30

    func symbol(_ direction: SkipDirection) -> String {
        switch direction {
        case .back: "\(rawValue).arrow.trianglehead.counterclockwise"
        case .forward: "\(rawValue).arrow.trianglehead.clockwise"
        }
    }
}

enum SkipDirection: Hashable {
    case back
    case forward
}

/// A run of skips coalesced into one badge, such as "+30s" after three taps forward.
/// `direction` is the latest tap, so the badge sits on the button last pressed.
struct SkipBurst: Equatable {
    let direction: SkipDirection
    let totalSeconds: Int
}

/// Time, scrubbing, and skipping for one `AVPlayer`.
///
/// `isPlaying` is read from the player, never written by views. The player's rate has several
/// writers: these controls, `MediaViewer`'s interruption and lock handling, the Picture in
/// Picture window, and the system. The player is the merge point, and this model observes it.
///
/// The model lives as long as one `run()`. It does not depend on the chrome being on screen, so
/// the timeline reappears at the right time instead of starting from 0:00.
@MainActor @Observable
final class PlaybackTransport {
    static let skipInterval: SkipInterval = .ten
    private static let burstLifetime: Duration = .milliseconds(750)

    let player: AVPlayer
    private(set) var isPlaying: Bool
    private(set) var duration: Double = 0
    /// What the timeline shows: the player's time, or the target of a seek still in flight.
    private(set) var position: Double = 0
    private(set) var isScrubbing = false
    /// Non-nil while a skip badge should be on screen.
    private(set) var skipBurst: SkipBurst?
    /// Counts taps per direction, for per-tap symbol effects and haptics.
    private(set) var skipTaps: [SkipDirection: Int] = [:]

    @ObservationIgnored private var wasPlayingBeforeScrub = false
    @ObservationIgnored private var pendingSeek: Double?
    @ObservationIgnored private var burstExpiry: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false

    init(player: AVPlayer) {
        self.player = player
        isPlaying = player.rate > 0
    }

    /// Observes the player until the calling task is cancelled, then removes its observers.
    /// A second call while one is running returns at once.
    func run() async {
        guard !isRunning else { return }
        isRunning = true
        let (changes, continuation) = AsyncStream.makeStream(
            of: Void.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600),
            queue: .main
        ) { _ in
            continuation.yield()
        }
        let rateObservation = player.observe(\.rate) { _, _ in
            continuation.yield()
        }

        refresh()
        for await _ in changes {
            refresh()
        }

        rateObservation.invalidate()
        player.removeTimeObserver(timeObserver)
        burstExpiry?.cancel()
        isRunning = false
    }

    /// Restarts from the beginning when resuming a finished item.
    func togglePlayback() {
        if player.rate > 0 {
            player.pause()
        } else {
            if duration > 0, player.currentTime().seconds >= duration - 0.05 {
                seek(to: 0, precise: true)
            }
            player.play()
        }
        refresh()
    }

    /// Seeks from the last requested target while a seek is in flight. AVPlayer seeks are
    /// asynchronous, so `currentTime()` lags behind rapid taps. The rate is left alone.
    func skip(_ direction: SkipDirection) {
        let step = Self.skipInterval.rawValue
        let signedStep = direction == .forward ? step : -step
        let current = pendingSeek ?? player.currentTime().seconds
        guard current.isFinite else { return }
        var target = max(current + Double(signedStep), 0)
        if duration > 0 {
            target = min(target, duration)
        }
        seek(to: target, precise: true)

        skipBurst = SkipBurst(
            direction: direction,
            totalSeconds: (skipBurst?.totalSeconds ?? 0) + signedStep
        )
        skipTaps[direction, default: 0] += 1
        burstExpiry?.cancel()
        burstExpiry = Task { [weak self] in
            try? await Task.sleep(for: Self.burstLifetime)
            guard !Task.isCancelled else { return }
            self?.skipBurst = nil
        }
    }

    /// Pauses for the drag and remembers whether playback was running.
    func beginScrub() {
        guard !isScrubbing else { return }
        wasPlayingBeforeScrub = player.rate > 0
        isScrubbing = true
        player.pause()
        refresh()
    }

    /// Coarse while dragging, to keep the preview responsive. Exact outside a drag, which is
    /// how VoiceOver adjusts the timeline.
    func scrub(to seconds: Double) {
        var target = max(seconds, 0)
        if duration > 0 {
            target = min(target, duration)
        }
        seek(to: target, precise: !isScrubbing)
    }

    /// Exact seek to the last target. Resumes only if playback was running before the drag.
    func endScrub() {
        guard isScrubbing else { return }
        isScrubbing = false
        seek(to: position, precise: true)
        if wasPlayingBeforeScrub {
            player.play()
        }
        refresh()
    }

    private func seek(to seconds: Double, precise: Bool) {
        position = seconds
        pendingSeek = seconds
        let tolerance = precise ? CMTime.zero : CMTime(seconds: 0.15, preferredTimescale: 600)
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.pendingSeek == seconds else { return }
                self.pendingSeek = nil
            }
        }
    }

    /// Assigns only on change. Observation notifies on every write, and `MediaViewer` reads
    /// `isPlaying` in its body, so a write per tick would re-render the whole viewer.
    private func refresh() {
        let playing = player.rate > 0
        if playing != isPlaying {
            isPlaying = playing
        }
        if let seconds = player.currentItem?.duration.seconds,
           seconds.isFinite, seconds > 0, seconds != duration {
            duration = seconds
        }
        guard !isScrubbing, pendingSeek == nil else { return }
        let now = player.currentTime().seconds
        if now.isFinite, now != position {
            position = now
        }
    }
}
