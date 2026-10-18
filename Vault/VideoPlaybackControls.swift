import SwiftUI
import AVFoundation

/// One extra control in the row under the system-style transport.
///
/// The row scrolls, so adding a button is another value here. AirPlay is not one of these.
/// The system route picker has to stay a real `AVRoutePickerView`.
struct PlaybackAccessory: Identifiable {
    var id: String
    var title: String
    var systemImage: String
    var isOn: Bool
    /// False while the action cannot succeed yet, such as Picture in Picture before the
    /// player layer is ready. The button stays visible so the row does not jump.
    var isEnabled = true
    var accessibilityValue: String
    var action: () -> Void
}

/// Play, skip, and a seekable timeline for vault video, laid out like the system player.
///
/// The skip and play controls sit on the picture. The timeline and the accessory row sit
/// on the bottom edge. Dragging the timeline seeks live. Playback is suspended for the drag
/// and resumes afterwards only if it was already running.
struct VideoPlaybackControls: View {
    /// The skip glyphs below spell out this interval, so the two must change together.
    private static let skipInterval: Double = 10
    private static let transportSpacing: CGFloat = 40
    private static let landscapeMaxWidth: CGFloat = 680
    private static let skipFeedbackDelay: Duration = .milliseconds(750)
    private static let skipFeedbackFadeDuration = 0.35

    let player: AVPlayer
    /// Reported upward so the viewer can auto-hide chrome only while playback is actually running.
    @Binding var isPlaying: Bool
    /// Lets the viewer restart its auto-hide countdown for actions that leave playback state
    /// untouched. Skipping would otherwise let the chrome disappear mid-tap.
    var onInteraction: (() -> Void)?
    var isLandscape = false
    var accessories: [PlaybackAccessory] = []
    var showsAirPlay = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.calcTheme) private var theme
    @ScaledMetric(relativeTo: .largeTitle) private var playSymbol = 56
    @ScaledMetric(relativeTo: .title2) private var skipSymbol = 40
    @ScaledMetric(relativeTo: .largeTitle) private var playSide = 108
    @ScaledMetric(relativeTo: .title2) private var skipSide = 88

    @State private var duration: Double = 0
    @State private var displayTime: Double = 0
    @State private var isScrubbing = false
    @State private var wasPlayingBeforeScrub = false
    @State private var timeObserver: Any?
    @State private var skipFeedbackTotal = 0
    @State private var skipFeedbackForward = true
    @State private var skipFeedbackIsActive = false
    @State private var skipFeedbackIsVisible = false
    @State private var skipFeedbackRevision = 0
    /// A time observer may only be removed from the player that created it, and SwiftUI can hand
    /// this view a new player while reusing its state, so the owner is tracked alongside it.
    @State private var observedPlayer: AVPlayer?

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .background { scrim }
            .overlay { transportCluster }
            .overlay(alignment: .bottom) {
                VStack(spacing: 2) {
                    if !accessories.isEmpty || showsAirPlay {
                        accessoryRow
                    }
                    timelineRow
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                }
                .frame(maxWidth: isLandscape ? Self.landscapeMaxWidth : .infinity)
                .safeAreaPadding(.horizontal)
                .safeAreaPadding(.bottom)
            }
            .onChange(of: displayTime) { _, newValue in
                guard isScrubbing else { return }
                seek(to: newValue, precise: false)
            }
            .onAppear(perform: attachObserver)
            .onChange(of: player) { _, _ in attachObserver() }
            .onDisappear(perform: detachObserver)
            .task(id: skipFeedbackRevision) {
                await dismissSkipFeedback(afterRevision: skipFeedbackRevision)
            }
    }

    /// The system video player keeps the picture clear and only feathers the top and bottom,
    /// where the chrome sits. A full-screen material hides the frame.
    private var scrim: some View {
        ZStack {
            if !reduceTransparency {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask { scrimFade }
            }
            LinearGradient(stops: darkeningStops, startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var scrimFade: some View {
        LinearGradient(
            stops: [
                .init(color: .white, location: 0),
                .init(color: .white.opacity(0.45), location: 0.12),
                .init(color: .clear, location: 0.28),
                .init(color: .clear, location: 0.62),
                .init(color: .white.opacity(0.55), location: 0.78),
                .init(color: .white, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var darkeningStops: [Gradient.Stop] {
        let top = reduceTransparency ? 0.62 : 0.42
        let bottom = reduceTransparency ? 0.75 : 0.5
        return [
            .init(color: .black.opacity(top), location: 0),
            .init(color: .clear, location: 0.26),
            .init(color: .clear, location: 0.64),
            .init(color: .black.opacity(bottom), location: 1)
        ]
    }

    private var transportCluster: some View {
        HStack(spacing: Self.transportSpacing) {
            skipButton(forward: false)
            playPauseButton
            skipButton(forward: true)
        }
        .shadow(color: .black.opacity(0.45), radius: 10, y: 2)
        .overlay { skipFeedbackBadge }
    }

    private var accessoryRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(accessories) { accessory in
                    accessoryButton(accessory)
                }
                if showsAirPlay {
                    AirPlayRouteButton(activeTint: theme.vaultAccent)
                        .frame(width: 44, height: 44)
                }
            }
            .padding(.horizontal, 12)
        }
        .scrollIndicators(.automatic)
        .frame(height: 48)
    }

    private var timelineRow: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(timeLabel(displayTime))
                            .monospacedDigit()
                            .accessibilityHidden(true)
                        Spacer()
                        Text(timeLabel(duration))
                            .monospacedDigit()
                            .accessibilityHidden(true)
                    }
                    playbackSlider
                }
            } else {
                HStack(spacing: 8) {
                    Text(timeLabel(displayTime))
                        .font(.caption.weight(.semibold))
                        .contentTransition(reduceMotion ? .identity : .interpolate)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: displayTime)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)

                    playbackSlider

                    Text(timeLabel(duration))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(.white)
    }

    private var playbackSlider: some View {
        Slider(
            value: $displayTime,
            in: 0...max(duration, 0.1),
            onEditingChanged: { editing in
                if editing {
                    beginScrub()
                } else {
                    endScrub()
                }
            }
        )
        .frame(minHeight: 44)
        .tint(.white)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(timeLabel(displayTime)) of \(timeLabel(duration))")
        .accessibilityHint("Adjusts the current playback position.")
        .accessibilityIdentifier("media.playbackPosition")
    }

    private func accessoryButton(_ accessory: PlaybackAccessory) -> some View {
        Button(accessory.title, systemImage: accessory.systemImage) {
            onInteraction?()
            accessory.action()
        }
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .foregroundStyle(accessory.isOn ? theme.vaultAccent : .white)
        .opacity(accessory.isEnabled ? 1 : 0.4)
        .disabled(!accessory.isEnabled)
        .frame(minWidth: 44, minHeight: 44)
        .background {
            if accessory.isOn {
                Circle()
                    .strokeBorder(.white.opacity(0.9), lineWidth: 1.5)
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityValue(accessory.accessibilityValue)
        .accessibilityIdentifier(accessory.id)
        .accessibilityAddTraits(accessory.isOn ? .isSelected : [])
    }

    private var playPauseButton: some View {
        Button(
            isPlaying ? String(localized: "Pause") : String(localized: "Play"),
            systemImage: isPlaying ? "pause.fill" : "play.fill"
        ) {
            togglePlayback()
        }
        .labelStyle(.iconOnly)
        .font(.system(size: playSymbol, weight: .medium))
        .foregroundStyle(.white)
        .frame(width: playSide, height: playSide)
        .contentShape(Rectangle())
        .accessibilityIdentifier("media.playPause")
    }

    @ViewBuilder
    private var skipFeedbackBadge: some View {
        if skipFeedbackIsActive {
            let forward = skipFeedbackForward
            let buttonCentre = playSide / 2 + Self.transportSpacing + skipSide / 2
            let travel: CGFloat = reduceMotion || skipFeedbackIsVisible ? 0 : 18

            Text(skipFeedbackText)
                .font(.headline.bold())
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.thinMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(.white.opacity(0.18), lineWidth: 1)
                }
                .contentTransition(.numericText(value: Double(skipFeedbackTotal)))
                .opacity(skipFeedbackIsVisible ? 1 : 0)
                .scaleEffect(reduceMotion ? 1 : (skipFeedbackIsVisible ? 1 : 0.82))
                .offset(
                    x: skipBadgeX(forward: forward, buttonCentre: buttonCentre, travel: travel),
                    y: -(playSide / 2) - 20 - travel
                )
                .accessibilityHidden(true)
        }
    }

    private func skipBadgeX(forward: Bool, buttonCentre: CGFloat, travel: CGFloat) -> CGFloat {
        let ltr = forward ? buttonCentre + travel : -buttonCentre - travel
        return layoutDirection == .rightToLeft ? -ltr : ltr
    }

    private func skipButton(forward: Bool) -> some View {
        let seconds = Int(Self.skipInterval.rounded())
        let title = forward
            ? String(localized: "Skip forward \(seconds) seconds")
            : String(localized: "Skip back \(seconds) seconds")
        let symbol = forward
            ? "10.arrow.trianglehead.clockwise"
            : "10.arrow.trianglehead.counterclockwise"
        return Button(title, systemImage: symbol) {
            skip(by: forward ? Self.skipInterval : -Self.skipInterval)
        }
        .labelStyle(.iconOnly)
        .font(.system(size: skipSymbol, weight: .medium))
        .foregroundStyle(.white)
        .frame(width: skipSide, height: skipSide)
        .contentShape(Rectangle())
        .accessibilityIdentifier(forward ? "media.skipForward" : "media.skipBack")
    }

    private func togglePlayback() {
        if player.rate > 0 {
            player.pause()
            isPlaying = false
        } else {
            // Restart from the beginning when resuming a finished item.
            if duration > 0, player.currentTime().seconds >= duration - 0.05 {
                player.seek(to: .zero)
            }
            player.play()
            isPlaying = true
        }
    }

    /// Seeking does not touch the rate, so playback continues across a skip. The slider is moved
    /// up front rather than waiting on the periodic observer, which can be up to 0.2s away.
    private func skip(by seconds: Double) {
        onInteraction?()
        // AVPlayer seeks asynchronously, so use the displayed target during a rapid sequence.
        // Reading currentTime() for every tap can otherwise repeatedly seek from a stale value.
        let current = isScrubbing || skipFeedbackIsActive
            ? displayTime
            : player.currentTime().seconds
        guard current.isFinite else { return }
        var target = max(current + seconds, 0)
        if duration > 0 {
            target = min(target, duration)
        }
        displayTime = target
        seek(to: target, precise: true)
        showSkipFeedback(for: seconds)
    }

    private var skipFeedbackText: String {
        if skipFeedbackTotal > 0 {
            return "+\(skipFeedbackTotal)s"
        }
        if skipFeedbackTotal < 0 {
            return "−\(abs(skipFeedbackTotal))s"
        }
        return "0s"
    }

    private func showSkipFeedback(for seconds: Double) {
        let increment = Int(seconds.rounded())
        let animation: Animation? = reduceMotion
            ? .easeOut(duration: 0.12)
            : .spring(response: 0.24, dampingFraction: 0.76)

        withAnimation(animation) {
            skipFeedbackTotal += increment
            skipFeedbackForward = seconds > 0
            skipFeedbackIsActive = true
            skipFeedbackIsVisible = true
            skipFeedbackRevision &+= 1
        }
    }

    private func dismissSkipFeedback(afterRevision revision: Int) async {
        guard skipFeedbackIsActive else { return }
        try? await Task.sleep(for: Self.skipFeedbackDelay)
        guard !Task.isCancelled, revision == skipFeedbackRevision else { return }

        withAnimation(.easeOut(duration: Self.skipFeedbackFadeDuration)) {
            skipFeedbackIsVisible = false
        }

        try? await Task.sleep(for: .seconds(Self.skipFeedbackFadeDuration))
        guard !Task.isCancelled, revision == skipFeedbackRevision else { return }
        skipFeedbackIsActive = false
        skipFeedbackTotal = 0
    }

    private func beginScrub() {
        wasPlayingBeforeScrub = player.rate > 0
        isScrubbing = true
        player.pause()
        isPlaying = false
    }

    private func endScrub() {
        isScrubbing = false
        seek(to: displayTime, precise: true)
        if wasPlayingBeforeScrub {
            player.play()
            isPlaying = true
        }
    }

    /// Coarse tolerance while dragging keeps the preview responsive; the final seek is exact.
    private func seek(to seconds: Double, precise: Bool) {
        let target = CMTime(seconds: seconds, preferredTimescale: 600)
        if precise {
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        } else {
            let tolerance = CMTime(seconds: 0.15, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: tolerance, toleranceAfter: tolerance)
        }
    }

    private func attachObserver() {
        guard observedPlayer !== player || timeObserver == nil else { return }
        detachObserver()

        let target = player
        isScrubbing = false
        duration = 0
        displayTime = 0
        isPlaying = target.rate > 0

        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
        timeObserver = target.addPeriodicTimeObserver(
            forInterval: interval,
            queue: .main
        ) { time in
            MainActor.assumeIsolated {
                if let itemDuration = target.currentItem?.duration.seconds,
                   itemDuration.isFinite,
                   itemDuration > 0 {
                    duration = itemDuration
                }
                guard !isScrubbing else { return }
                displayTime = time.seconds
                isPlaying = target.rate > 0
            }
        }
        observedPlayer = target
    }

    private func detachObserver() {
        if let timeObserver, let observedPlayer {
            observedPlayer.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        observedPlayer = nil
    }

    private func timeLabel(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let minutes = total / 60
        let remainder = total % 60
        if minutes >= 60 {
            return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, remainder)
        }
        return String(format: "%d:%02d", minutes, remainder)
    }
}

#if DEBUG
private struct VideoPlaybackControlsPreview: View {
    @State private var isPlaying = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.15, green: 0.18, blue: 0.28), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VideoPlaybackControls(
                player: Self.previewPlayer,
                isPlaying: $isPlaying,
                accessories: [
                    PlaybackAccessory(
                        id: "media.volume",
                        title: "Volume",
                        systemImage: "speaker.wave.2.fill",
                        isOn: false,
                        accessibilityValue: "60 percent",
                        action: {}
                    ),
                    PlaybackAccessory(
                        id: "media.pictureInPicture",
                        title: "Picture in Picture",
                        systemImage: "pip.enter",
                        isOn: false,
                        accessibilityValue: "Off",
                        action: {}
                    )
                ],
                showsAirPlay: false
            )
        }
    }

    /// The sample clip is `Resources/sample-video.mp4`, copied into the app bundle.
    /// The temporary directory is a different folder, so a path there never sees this file.
    private static var previewPlayer: AVPlayer {
        guard let url = Bundle.main.url(forResource: "sample-video", withExtension: "mp4") else {
            return AVPlayer()
        }
        let player = AVPlayer(url: url)
        VaultVideoOutput.apply(to: player, airPlayEnabled: false)
        return player
    }
}

#Preview("Playback Controls") {
    VideoPlaybackControlsPreview()
}

#Preview("Playback Controls — Landscape", traits: .landscapeLeft) {
    VideoPlaybackControlsPreview()
}
#endif
