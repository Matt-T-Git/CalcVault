import AVFoundation
import Observation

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

struct SkipBurst: Equatable {
    let direction: SkipDirection
    let totalSeconds: Int
}

/// `isPlaying` is read from the player, never written by views.
@MainActor @Observable
final class PlaybackTransport {
    static let skipInterval: SkipInterval = .ten
    private static let burstLifetime: Duration = .milliseconds(1_400)

    let player: AVPlayer
    private(set) var isPlaying: Bool
    private(set) var duration: Double = 0
    private(set) var position: Double = 0
    private(set) var isScrubbing = false
    private(set) var skipBurst: SkipBurst?
    private(set) var skipTaps: [SkipDirection: Int] = [:]

    @ObservationIgnored private var wasPlayingBeforeScrub = false
    @ObservationIgnored private var pendingSeek: Double?
    @ObservationIgnored private var burstExpiry: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false

    init(player: AVPlayer) {
        self.player = player
        isPlaying = player.rate > 0
    }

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

    func beginScrub() {
        guard !isScrubbing else { return }
        wasPlayingBeforeScrub = player.rate > 0
        isScrubbing = true
        player.pause()
        refresh()
    }

    func scrub(to seconds: Double) {
        var target = max(seconds, 0)
        if duration > 0 {
            target = min(target, duration)
        }
        seek(to: target, precise: !isScrubbing)
    }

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
