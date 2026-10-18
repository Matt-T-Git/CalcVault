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
    private static let transportSpacing: CGFloat = 40
    private static let landscapeMaxWidth: CGFloat = 680

    let transport: PlaybackTransport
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
            skipButton(.back)
            playPauseButton
            skipButton(.forward)
        }
        .shadow(color: .black.opacity(0.45), radius: 10, y: 2)
        .overlay { skipFeedbackBadge }
        .animation(
            reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.24, dampingFraction: 0.76),
            value: transport.skipBurst
        )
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
                        Text(timeLabel(transport.position))
                            .monospacedDigit()
                            .accessibilityHidden(true)
                        Spacer()
                        Text(timeLabel(transport.duration))
                            .monospacedDigit()
                            .accessibilityHidden(true)
                    }
                    playbackSlider
                }
            } else {
                HStack(spacing: 8) {
                    Text(timeLabel(transport.position))
                        .font(.caption.weight(.semibold))
                        .contentTransition(reduceMotion ? .identity : .interpolate)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: transport.position)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)

                    playbackSlider

                    Text(timeLabel(transport.duration))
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
            value: Binding(get: { transport.position }, set: { transport.scrub(to: $0) }),
            in: 0...max(transport.duration, 0.1),
            onEditingChanged: { editing in
                if editing {
                    transport.beginScrub()
                } else {
                    transport.endScrub()
                }
            }
        )
        .frame(minHeight: 44)
        .tint(.white)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(timeLabel(transport.position)) of \(timeLabel(transport.duration))")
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
            transport.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
            systemImage: transport.isPlaying ? "pause.fill" : "play.fill"
        ) {
            transport.togglePlayback()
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
        if let burst = transport.skipBurst {
            let buttonCentre = playSide / 2 + Self.transportSpacing + skipSide / 2

            Text(skipFeedbackText(burst.totalSeconds))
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
                .contentTransition(.numericText(value: Double(burst.totalSeconds)))
                .offset(
                    x: skipBadgeX(forward: burst.direction == .forward, buttonCentre: buttonCentre),
                    y: -(playSide / 2) - 20
                )
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .scale(scale: 0.82)).combined(with: .offset(y: 18))
                )
                .accessibilityHidden(true)
        }
    }

    private func skipBadgeX(forward: Bool, buttonCentre: CGFloat) -> CGFloat {
        let ltr = forward ? buttonCentre : -buttonCentre
        return layoutDirection == .rightToLeft ? -ltr : ltr
    }

    private func skipButton(_ direction: SkipDirection) -> some View {
        let seconds = PlaybackTransport.skipInterval.rawValue
        let title = direction == .forward
            ? String(localized: "Skip forward \(seconds) seconds")
            : String(localized: "Skip back \(seconds) seconds")
        return Button(title, systemImage: PlaybackTransport.skipInterval.symbol(direction)) {
            onInteraction?()
            transport.skip(direction)
        }
        .labelStyle(.iconOnly)
        .font(.system(size: skipSymbol, weight: .medium))
        .foregroundStyle(.white)
        .frame(width: skipSide, height: skipSide)
        .contentShape(Rectangle())
        .accessibilityIdentifier(direction == .forward ? "media.skipForward" : "media.skipBack")
    }

    private func skipFeedbackText(_ total: Int) -> String {
        if total > 0 {
            return "+\(total)s"
        }
        if total < 0 {
            return "−\(abs(total))s"
        }
        return "0s"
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
    @State private var transport = PlaybackTransport(player: Self.previewPlayer)

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.15, green: 0.18, blue: 0.28), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VideoPlaybackControls(
                transport: transport,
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
        .task { await transport.run() }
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
