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
    /// Held while the volume row is open so the chrome cannot fade mid-adjustment.
    @Binding var suppressAutoHide: Bool

    @State private var duration: Double = 0
    @State private var displayTime: Double = 0
    @State private var isScrubbing = false
    @State private var wasPlayingBeforeScrub = false
    @State private var volume: Float = 1
    @State private var showVolume = false
    @State private var timeObserver: Any?
    /// A time observer may only be removed from the player that created it, and SwiftUI can hand
    /// this view a new player while reusing its state — so the owner is tracked alongside it.
    @State private var observedPlayer: AVPlayer?

    var body: some View {
        VStack(spacing: 8) {
            if showVolume {
                volumeRow
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            transportRow
        }
        .onChange(of: showVolume) { _, isOpen in
            suppressAutoHide = isOpen
        }
        .onDisappear { suppressAutoHide = false }
    }

    private var volumeRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(CalcTheme.vaultSecondary)

            Slider(value: $volume, in: 0...1) { editing in
                if !editing {
                    persistVolume()
                }
            }
            .tint(CalcTheme.vaultAccent)

            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(CalcTheme.vaultSecondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.horizontal, 16)
        .onChange(of: volume) { _, newValue in
            player.volume = newValue
        }
    }

    private var transportRow: some View {
        HStack(spacing: 12) {
            Button {
                togglePlayback()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(isPlaying ? "Pause" : "Play")

            Text(timeLabel(displayTime))
                .frame(minWidth: 42, alignment: .leading)
                .monospacedDigit()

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
            .tint(CalcTheme.vaultAccent)

            Text(timeLabel(duration))
                .frame(minWidth: 42, alignment: .trailing)
                .monospacedDigit()

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showVolume.toggle()
                }
            } label: {
                Image(systemName: volumeIcon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(showVolume ? CalcTheme.vaultAccent : .white)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Volume")
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.horizontal, 16)
        .onChange(of: displayTime) { _, newValue in
            guard isScrubbing else { return }
            seek(to: newValue, precise: false)
        }
        .onAppear(perform: attachObserver)
        .onChange(of: player) { _, _ in attachObserver() }
        .onDisappear(perform: detachObserver)
    }

    private var volumeIcon: String {
        if volume <= 0.001 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func persistVolume() {
        let level = volume
        Task {
            var config = VaultConfig.load()
            config.videoVolume = level
            try? config.save()
        }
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
        volume = target.volume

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
