import SwiftUI
import AVFoundation

/// Play/pause and a seekable timeline for vault video playback.
///
/// Dragging the timeline seeks the main video live rather than waiting for release. Playback is
/// suspended for the duration of the drag so it cannot fight the scrub position, and resumes
/// afterwards only if it was already running.
struct VideoPlaybackControls: View {
    let player: AVPlayer
    /// Reported upward so the viewer can auto-hide chrome only while playback is actually running.
    @Binding var isPlaying: Bool
    /// Owned by the viewer so the vertical sliders can sit outside this bar.
    @Binding var volume: Float
    @Binding var showVolume: Bool
    @Binding var showBrightness: Bool
    @Binding var videoFillsScreen: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var duration: Double = 0
    @State private var displayTime: Double = 0
    @State private var isScrubbing = false
    @State private var wasPlayingBeforeScrub = false
    @State private var timeObserver: Any?
    /// A time observer may only be removed from the player that created it, and SwiftUI can hand
    /// this view a new player while reusing its state — so the owner is tracked alongside it.
    @State private var observedPlayer: AVPlayer?

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showBrightness.toggle()
                    }
                } label: {
                    circularIcon("sun.max.fill", isActive: showBrightness, size: 13)
                }
                .frame(width: 44, height: 44)
                .accessibilityLabel("Brightness")
                .accessibilityValue(showBrightness ? "Shown" : "Hidden")
                .accessibilityIdentifier("media.brightness")

                Button {
                    togglePlayback()
                } label: {
                    circularIcon(isPlaying ? "pause.fill" : "play.fill", isActive: false, size: 15)
                }
                .frame(width: 44, height: 44)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("media.playPause")

                Spacer(minLength: 0)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showVolume.toggle()
                    }
                } label: {
                    circularIcon(volumeIcon, isActive: showVolume, size: 13)
                }
                .frame(width: 44, height: 44)
                .accessibilityLabel("Volume")
                .accessibilityValue("\(Int(volume * 100)) percent")
                .accessibilityIdentifier("media.volume")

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
                        size: 12
                    )
                }
                .frame(width: 44, height: 44)
                .accessibilityLabel(videoFillsScreen ? "Fit Video to Screen" : "Fill Screen")
                .accessibilityIdentifier("media.fitFill")
            }

            HStack(spacing: 8) {
                Text(timeLabel(displayTime))
                    .frame(alignment: .leading)
                    .monospacedDigit()
                    .accessibilityHidden(true)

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
                .tint(CalcTheme.vaultAccent)
                .accessibilityLabel("Playback position")
                .accessibilityValue("\(timeLabel(displayTime)) of \(timeLabel(duration))")
                .accessibilityHint("Adjusts the current playback position.")
                .accessibilityIdentifier("media.playbackPosition")
                
                Text(timeLabel(duration))
                    .frame(alignment: .trailing)
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .foregroundStyle(.white)
        .padding(.horizontal, 32)
        .padding(.vertical, 10)
        .background {
            if reduceTransparency {
                Capsule().fill(Color.black.opacity(0.92))
            } else {
                Capsule().fill(.ultraThinMaterial)
            }
        }
        .padding(.horizontal, 16)
        .onChange(of: displayTime) { _, newValue in
            guard isScrubbing else { return }
            seek(to: newValue, precise: false)
        }
        .onAppear(perform: attachObserver)
        .onChange(of: player) { _, _ in attachObserver() }
        .onDisappear(perform: detachObserver)
    }

    /// A filled circle makes it obvious these are buttons rather than status glyphs.
    private func circularIcon(_ systemName: String, isActive: Bool, size: CGFloat) -> some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(isActive ? .black : .white)
            .frame(width: 32, height: 32)
            .background(
                Circle().fill(isActive ? CalcTheme.vaultAccent : Color.white.opacity(0.18))
            )
            .contentShape(Circle())
    }

    private var volumeIcon: String {
        if volume <= 0.001 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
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
