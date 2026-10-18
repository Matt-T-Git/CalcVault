import SwiftUI
import AVFoundation

/// Play/pause and a seekable timeline for vault video playback.
///
/// Dragging the timeline seeks the main video live rather than waiting for release. Playback is
/// suspended for the duration of the drag so it cannot fight the scrub position, and resumes
/// afterwards only if it was already running.
struct VideoPlaybackControls: View {
    /// The skip glyphs below spell out this interval, so the two must change together.
    private static let skipInterval: Double = 10
    private static let transportSpacing: CGFloat = 12
    private static let transportSpacingLandscape: CGFloat = 28
    private static let landscapeMaxWidth: CGFloat = 680
    private static let skipFeedbackDelay: Duration = .milliseconds(750)
    private static let skipFeedbackFadeDuration = 0.35
    /// How far the running-total badge floats above the bar so it clears the scrubber row.
    private static let skipFeedbackLift: CGFloat = 44

    let player: AVPlayer
    /// Reported upward so the viewer can auto-hide chrome only while playback is actually running.
    @Binding var isPlaying: Bool
    /// Owned by the viewer so the vertical sliders can sit outside this bar.
    @Binding var volume: Float
    @Binding var showVolume: Bool
    @Binding var showBrightness: Bool
    @Binding var videoFillsScreen: Bool
    /// Lets the viewer restart its auto-hide countdown for actions that leave playback state
    /// untouched — skipping would otherwise let the chrome disappear mid-tap.
    var onInteraction: (() -> Void)?
    /// Landscape gives the bar far more width than the transport needs, so the cluster is
    /// opened up rather than left looking cramped in the middle of a wide capsule.
    var isLandscape = false
    /// Audio keeps play/pause, skip, timeline, and volume — brightness and fit/fill are video-only.
    var includesVideoChrome = true
    var showsPictureInPicture = false
    var isPictureInPictureActive = false
    var onTogglePictureInPicture: (() -> Void)?
    var showsAirPlay = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.calcTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var scaledPlayPauseDiameter = 60.0
    @ScaledMetric(relativeTo: .body) private var scaledSkipDiameter = 44.0
    @ScaledMetric(relativeTo: .caption) private var scaledToggleDiameter = 34.0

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
    /// this view a new player while reusing its state — so the owner is tracked alongside it.
    @State private var observedPlayer: AVPlayer?

    var body: some View {
        VStack(spacing: 0) {
            timelineRow
                .padding(.horizontal, 8)
                .padding(.top, 8)
            if showsPictureInPicture || showsAirPlay {
                externalPlaybackRow
            }
            transportRow
                .padding(.bottom, 8)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .frame(maxWidth: isLandscape ? Self.landscapeMaxWidth : .infinity)
        .background {
            if reduceTransparency {
                Capsule().fill(Color.black.opacity(0.92))
            } else {
                Capsule().fill(.ultraThinMaterial)
            }
        }
        .overlay(alignment: .top) { skipFeedbackBadge }
        .padding(.horizontal, 16)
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
                    volumeButton
                }
            } else {
                HStack(spacing: 8) {
                    Text(timeLabel(displayTime))
                        .contentTransition(reduceMotion ? .identity : .interpolate)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: displayTime)
                        .monospacedDigit()
                        .accessibilityHidden(true)

                    playbackSlider

                    Text(timeLabel(duration))
                        .monospacedDigit()
                        .accessibilityHidden(true)

                    /// Volume rides with the scrubber so the transport row keeps one toggle per side, which lets the transport sit dead centre with even gaps either side of it.
                    volumeButton
                }
            }
        }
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
        .tint(theme.vaultAccent)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(timeLabel(displayTime)) of \(timeLabel(duration))")
        .accessibilityHint("Adjusts the current playback position.")
        .accessibilityIdentifier("media.playbackPosition")
    }

    private var externalPlaybackRow: some View {
        HStack(spacing: 16) {
            if showsPictureInPicture {
                pictureInPictureButton
            }
            if showsAirPlay {
                AirPlayRouteButton(activeTint: theme.vaultAccent)
                    .frame(width: 44, height: 44)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }

    private var pictureInPictureButton: some View {
        Button(action: togglePictureInPicture) {
            circularIcon(
                isPictureInPictureActive ? "pip.exit" : "pip.enter",
                isActive: isPictureInPictureActive,
                diameter: 44
            )
        }
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel("Picture in Picture")
        .accessibilityValue(isPictureInPictureActive ? "On" : "Off")
        .accessibilityIdentifier("media.pictureInPicture")
    }

    private var transportRow: some View {
        HStack(spacing: 0) {
            Group {
                if includesVideoChrome {
                    brightnessButton
                } else {
                    Color.clear
                        .frame(width: 48, height: 48)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: isLandscape ? Self.transportSpacingLandscape : Self.transportSpacing) {
                skipButton(forward: false)
                playPauseButton
                skipButton(forward: true)
            }

            Group {
                if includesVideoChrome {
                    fitFillButton
                } else {
                    Color.clear
                        .frame(width: 48, height: 48)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var playPauseButton: some View {
        Button {
            togglePlayback()
        } label: {
            circularIcon(
                isPlaying ? "pause.fill" : "play.fill",
                isActive: false,
                size: 28,
                diameter: scaledPlayPauseDiameter
            )
        }
        .frame(width: scaledPlayPauseDiameter, height: scaledPlayPauseDiameter)
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
        .accessibilityIdentifier("media.playPause")
    }

    /// Floats above the bar, horizontally centred on whichever skip button was tapped, so the
    /// running total reads as coming from that button without covering the scrubber.
    @ViewBuilder
    private var skipFeedbackBadge: some View {
        if skipFeedbackIsActive {
            let forward = skipFeedbackForward
            let spacing = isLandscape ? Self.transportSpacingLandscape : Self.transportSpacing
            let buttonCentre = scaledPlayPauseDiameter / 2 + spacing + scaledSkipDiameter / 2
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
                    y: -Self.skipFeedbackLift - travel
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
        return Button {
            skip(by: forward ? Self.skipInterval : -Self.skipInterval)
        } label: {
            circularIcon(
                forward ? "10.arrow.trianglehead.clockwise" : "10.arrow.trianglehead.counterclockwise",
                isActive: false,
                size: 19,
                diameter: scaledSkipDiameter
            )
        }
        .frame(width: scaledSkipDiameter, height: scaledSkipDiameter)
        .accessibilityLabel(
            forward
                ? String(localized: "Skip forward \(seconds) seconds")
                : String(localized: "Skip back \(seconds) seconds")
        )
        .accessibilityIdentifier(forward ? "media.skipForward" : "media.skipBack")
    }

    private var brightnessButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                showBrightness.toggle()
            }
        } label: {
            circularIcon("sun.max.fill", isActive: showBrightness, size: 13)
        }
        .frame(width: 48, height: 48)
        .accessibilityLabel("Brightness")
        .accessibilityValue(showBrightness ? "Shown" : "Hidden")
        .accessibilityIdentifier("media.brightness")
    }

    private var volumeButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                showVolume.toggle()
            }
        } label: {
            circularIcon(volumeIcon, isActive: showVolume, size: 13)
        }
        .frame(width: 48, height: 48)
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int(volume * 100)) percent")
        .accessibilityIdentifier("media.volume")
    }

    private var fitFillButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                videoFillsScreen.toggle()
            }
        } label: {
            circularIcon(
                videoFillsScreen
                    ? "arrow.down.right.and.arrow.up.left"
                    : "arrow.up.left.and.arrow.down.right",
                isActive: videoFillsScreen,
                size: 13
            )
        }
        .frame(width: 48, height: 48)
        .accessibilityLabel(videoFillsScreen ? "Fit Video to Screen" : "Fill Screen")
        .accessibilityIdentifier("media.fitFill")
    }

    /// A filled circle makes it obvious these are buttons rather than status glyphs.
    private func circularIcon(
        _ systemName: String,
        isActive: Bool,
        size _: CGFloat = 13,
        diameter: CGFloat? = nil
    ) -> some View {
        let resolvedDiameter = diameter ?? scaledToggleDiameter
        return Image(systemName: systemName)
            .font(.body.weight(.bold))
            .minimumScaleFactor(0.5)
            .foregroundStyle(isActive ? .black : .white)
            .frame(width: resolvedDiameter, height: resolvedDiameter)
            .background(
                Circle().fill(isActive ? theme.vaultAccent : Color.white.opacity(0.18))
            )
            .contentShape(Circle())
    }

    private var volumeIcon: String {
        if volume <= 0.001 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func togglePictureInPicture() {
        onInteraction?()
        onTogglePictureInPicture?()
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
/// Owns the bindings the control bar writes back to, so the toggles behave as they do in the viewer.
private struct VideoPlaybackControlsPreview: View {
    var volume: Float = 0.6
    var expandedSlider: Slider?
    var fillsScreen = false

    enum Slider {
        case volume
        case brightness
    }

    @State private var isPlaying = false
    @State private var currentVolume: Float = 0
    @State private var showVolume = false
    @State private var showBrightness = false
    @State private var videoFillsScreen = false
    @State private var isLandscape = false

    var body: some View {
        ZStack(alignment: .bottom) {
            // Stands in for video, so the material background has something to sample.
            LinearGradient(
                colors: [Color(red: 0.15, green: 0.18, blue: 0.28), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VideoPlaybackControls(
                player: Self.previewPlayer,
                isPlaying: $isPlaying,
                volume: $currentVolume,
                showVolume: $showVolume,
                showBrightness: $showBrightness,
                videoFillsScreen: $videoFillsScreen,
                isLandscape: isLandscape
            )
            .padding(.bottom, 40)
        }
        // Mirrors how MediaViewer derives the flag, so the preview exercises that path too.
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { isLandscape = proxy.size.width > proxy.size.height }
                    .onChange(of: proxy.size) { _, size in
                        isLandscape = size.width > size.height
                    }
            }
        }
        .onAppear {
            currentVolume = volume
            showVolume = expandedSlider == .volume
            showBrightness = expandedSlider == .brightness
            videoFillsScreen = fillsScreen
        }
    }

    /// Previews have no vault media to play. Drop a short clip at this path to exercise the
    /// timeline, duration labels, and the play/pause glyph — which follows the player's real
    /// rate, so it stays on Play while no item is loaded.
    private static var previewPlayer: AVPlayer {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("filesafe-preview.mov")
        guard FileManager.default.fileExists(atPath: url.path) else { return AVPlayer() }
        let player = AVPlayer(url: url)
        VaultVideoOutput.apply(to: player, airPlayEnabled: false)
        return player
    }
}

#Preview("Playback Controls") {
    VideoPlaybackControlsPreview()
}

#Preview("Playback Controls — Volume Open, Muted") {
    VideoPlaybackControlsPreview(volume: 0, expandedSlider: .volume)
}

#Preview("Playback Controls — Filling Screen") {
    VideoPlaybackControlsPreview(fillsScreen: true)
}

#Preview("Playback Controls — Landscape", traits: .landscapeLeft) {
    VideoPlaybackControlsPreview()
}
#endif
