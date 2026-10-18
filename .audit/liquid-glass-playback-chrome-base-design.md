# Candidate 1: semantic-slot control manifest + player-owned transport

The organising data shape is **one flat list of `ChromeControl` values, each tagged with a
semantic `ChromeSlot`**. A single overlay, `MediaChrome`, derives everything else from that list:
which glass group a control joins, whether the group draws as a circle or a capsule, what folds
into an overflow menu when space runs out, which side panel is open, and when the whole thing is
on screen. Playback state moves out of the view into a `PlaybackTransport` model that reads the
`AVPlayer` instead of being written by views.

This is a structural change, not a repaint. Today's chrome is four overlays in `MediaViewer`
(`topBar`, `VideoPlaybackControls`, two `VerticalLevelSlider`s), each with its own `!isImmersive`
check, plus a scrolling accessory row and a hard-coded skip-badge geometry. Those all collapse.

---

## 1. Usage (caller's view)

### README for the next contributor

> Media viewer chrome is data. To add a button, append one `ChromeControl` to
> `MediaViewer.chromeControls` and pick the slot by **meaning**:
>
> | Slot | Means | Lands |
> |---|---|---|
> | `.dismiss` | leaves the viewer | top leading, alone |
> | `.output` | sends the picture elsewhere (Picture in Picture, AirPlay) | beside dismiss |
> | `.item` | acts on the file, not playback (options menu) | top trailing |
> | `.adjustments` | changes how playback looks or sounds (brightness, volume, fit/fill, later speed, subtitles) | bottom trailing, above the timeline |
>
> One control in a slot draws as a glass circle. Two or more share one glass capsule. When a
> capsule runs out of room (narrow width, large Dynamic Type), trailing controls fold into a
> "More" menu inside the same capsule. You never touch layout, materials, animation, the
> immersive gate, or `#available(iOS 26, *)`. The control's `id` is its accessibility identifier.
>
> Transport (play, skip, timeline) is not a list entry. It appears whenever you pass a
> `PlaybackTransport`.

### Call site 1: `MediaViewer.body` (replaces four overlays and the `isVideoPlaying` binding)

```swift
@State private var transport: PlaybackTransport?

var body: some View {
    ZStack { /* black + paging TabView, unchanged */ }
        .overlay {
            MediaChrome(
                isVisible: !isImmersive,
                header: MediaChrome.Header(
                    title: currentItem.displayName,
                    position: ItemPosition(index: currentIndex, count: items.count)
                ),
                controls: chromeControls,
                transport: transport,
                isLandscape: isLandscape,
                onInteraction: { chromeInteractionToken = UUID() }
            )
        }
        // The transport's lifetime is this task. Changing player or leaving the viewer cancels it,
        // and cancellation removes the time observer. Nothing to remember to tear down.
        .task(id: activePlayer.map(ObjectIdentifier.init)) {
            guard let activePlayer else { transport = nil; return }
            let next = PlaybackTransport(player: activePlayer)
            transport = next
            await next.run()
        }
        .task(id: AutoHideKey(
            isImmersive: isImmersive,
            isVideoPlaying: transport?.isPlaying ?? false,   // read, never written
            slidersOpen: showVolume || showBrightness,
            interactionToken: chromeInteractionToken
        )) { /* unchanged countdown */ }
        // ...
}
```

### Call site 2: `MediaViewer.chromeControls` (replaces `topBar`, `playbackAccessories`, the Menu)

```swift
private var chromeControls: [ChromeControl] {
    var controls: [ChromeControl] = [
        .action(id: "media.close", slot: .dismiss,
                title: String(localized: "Close"), systemImage: "xmark") { dismiss() },
        .menu(id: "media.options", slot: .item,
              title: String(localized: "Item options"), systemImage: "ellipsis",
              sections: itemMenuSections),
    ]
    guard transport != nil else { return controls }   // images: just the top bar

    if showsPictureInPictureButton {
        controls.append(.toggle(
            id: "media.pictureInPicture", slot: .output,
            title: String(localized: "Picture in Picture"),
            systemImage: pictureInPicture.isActive ? "pip.exit" : "pip.enter",
            isOn: pictureInPicture.isActive,
            isEnabled: pictureInPicture.isActive || pictureInPicture.canStart,  // stays visible, dimmed
            accessibilityValue: pictureInPicture.isActive ? String(localized: "On") : String(localized: "Off"),
            action: pictureInPicture.toggle
        ))
    }
    if showsAirPlayButton {
        controls.append(.airPlay())          // id is fixed to "media.airPlay"; can never fold into a menu
    }
    if !isPlayingAudio {
        controls.append(.toggle(
            id: "media.brightness", slot: .adjustments,
            title: String(localized: "Brightness"), systemImage: "sun.max.fill",
            isOn: showBrightness,
            accessibilityValue: showBrightness ? String(localized: "Shown") : String(localized: "Hidden"),
            reveals: LevelPanel(edge: .leading, value: $brightness,
                                icon: "sun.max.fill", zeroIcon: "sun.min.fill"),
            action: { showBrightness.toggle() }
        ))
    }
    controls.append(.toggle(
        id: "media.volume", slot: .adjustments,
        title: String(localized: "Volume"), systemImage: volumeIcon,
        isOn: showVolume,
        accessibilityValue: String(localized: "\(Int(volume * 100)) percent"),
        reveals: LevelPanel(edge: .trailing, value: $volume,
                            icon: "speaker.wave.2.fill", zeroIcon: "speaker.slash.fill",
                            onCommit: persistVolume),
        action: { showVolume.toggle() }
    ))
    if !isPlayingAudio {
        controls.append(.toggle(
            id: "media.fitFill", slot: .adjustments,
            title: videoFillsScreen ? String(localized: "Fit Video to Screen") : String(localized: "Fill Screen"),
            systemImage: videoFillsScreen ? "arrow.down.right.and.arrow.up.left"
                                          : "arrow.up.left.and.arrow.down.right",
            isOn: videoFillsScreen,
            accessibilityValue: videoFillsScreen ? String(localized: "Fill") : String(localized: "Fit"),
            action: { withAnimation(.easeInOut(duration: 0.25)) { videoFillsScreen.toggle() } }
        ))
    }
    return controls
}

private var itemMenuSections: [ChromeMenuSection] {
    // Same entries as today's Menu, as values: favourite/rename/move/hide | share/save/copy | info/edit.
}
```

Note what is gone from the caller: no `withAnimation` around panel toggles (the chrome animates
its own panels), no `onInteraction` calls (every chrome tap restarts the countdown), no
`!isImmersive` anywhere except the one `isVisible:` argument.

### Call site 3: adding playback speed later (the extensibility test)

```swift
controls.append(.menu(
    id: "media.playbackSpeed", slot: .adjustments,
    title: String(localized: "Playback speed"),
    systemImage: "gauge.with.dots.needle.67percent",
    sections: [ChromeMenuSection(entries: PlaybackTransport.speeds.map { rate in
        ChromeMenuEntry(
            id: "media.playbackSpeed.\(rate)",
            title: rate.formatted(.number) + "×",
            isSelected: transport?.rate == rate
        ) { transport?.setRate(rate) }
    })]
))
```

One entry. On an iPhone in portrait the adjustments capsule now holds four glyphs; if it no
longer fits, fit/fill and speed fold into a trailing "More" menu automatically (both are
menu-representable). Speed needs `rate`/`setRate` on `PlaybackTransport`, which is a model change,
not a chrome change.

### Call site 4: audio items

Audio passes a transport and only the volume toggle. `MediaChrome` draws transport, timeline,
and a single volume circle in `.adjustments`, with no output group. No branch in the chrome.

---

## 2. Type sketch

### `Design/VaultGlass.swift`: the only file that knows about Liquid Glass

```swift
import SwiftUI

/// How strongly a glass surface reads. `selected` is the monochrome "on" state: a near-white
/// fill with a dark glyph, as the system player draws an active toggle.
enum VaultGlassProminence {
    case regular
    case selected
}

extension View {
    /// A frosted surface with a thin rim, clipped to `shape`.
    ///
    /// iOS 26+: `.glassEffect(.regular[.tint(.white)][.interactive()], in: shape)`. The system
    /// handles rim, refraction, Reduce Transparency, and the press response.
    /// iOS 18–25: `.ultraThinMaterial` fill, a 0.75pt white rim at 22% opacity, and a faint top
    /// highlight. With Reduce Transparency, an opaque near-black fill and a 30% rim instead.
    ///
    /// Invariant: chrome code never calls `.glassEffect`, `.ultraThinMaterial`, or `#available(iOS 26, *)`
    /// directly. Everything goes through here so the two OS paths cannot drift.
    func vaultGlass<S: Shape>(
        _ shape: S,
        prominence: VaultGlassProminence = .regular,
        interactive: Bool = false
    ) -> some View {
        fatalError("not implemented")
    }

    /// Ties a surface to a morph identity. iOS 26: `.glassEffectID(id, in: namespace)`, so a slot
    /// that gains a control morphs circle → capsule. Earlier: no-op (the frame animates instead).
    func vaultGlassID<ID: Hashable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        fatalError("not implemented")
    }

    /// iOS 26: `.glassEffectTransition(.materialize)`. Earlier: identity, so the caller's
    /// `.transition` does the work.
    func vaultGlassMaterializes() -> some View {
        fatalError("not implemented")
    }
}

/// Groups nearby glass surfaces so they sample the backdrop together and can morph.
/// iOS 26: `GlassEffectContainer(spacing:)`. Earlier: a plain container.
/// Wrap only the cluster, never the full screen, or taps stop falling through to the page.
struct VaultGlassGroup<Content: View>: View {
    init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) { fatalError("not implemented") }
    var body: some View { fatalError("not implemented") }
}

/// Press feedback for chrome buttons.
///
/// `.standalone`: the button owns a glass circle (transport, single-control slots).
/// `.member`: the button sits inside a capsule that owns the glass; only the glyph reacts.
///
/// Press: scale to 0.9 with `spring(response: 0.22, dampingFraction: 0.7)` and a slight
/// brightness lift. Reduce Motion: no scale, dim to 70% instead. On iOS 26 `.standalone`
/// defers to interactive glass and only adds the glyph dim.
/// Disabled: 40% glyph opacity, surface unchanged so the group keeps its shape.
struct VaultGlassButtonStyle: ButtonStyle {
    enum Role { case standalone, member }
    var role: Role
    var prominence: VaultGlassProminence = .regular
    func makeBody(configuration: Configuration) -> some View { fatalError("not implemented") }
}
```

### `Vault/ChromeControl.swift`: the manifest types

```swift
import SwiftUI

/// Where a control belongs, named by meaning. `MediaChrome` is the only place that maps a slot
/// to a screen position, so rearranging the chrome is one switch there and no caller changes.
/// Declaration order is reading order for VoiceOver within a zone.
enum ChromeSlot: CaseIterable, Hashable {
    /// Leaves the viewer. Top leading.
    case dismiss
    /// Sends the picture elsewhere: Picture in Picture, AirPlay. Beside `dismiss`.
    case output
    /// Acts on the file rather than playback: the options menu. Top trailing.
    case item
    /// Changes how playback looks or sounds. Bottom trailing, above the timeline.
    case adjustments
}

/// One button in the media chrome. Built only through the static factories below, so each kind
/// carries exactly the data it needs and fixed identifiers (AirPlay) cannot be mistyped.
struct ChromeControl: Identifiable {
    /// Also the accessibility identifier. Must be unique across the list; debug builds assert it.
    let id: String
    let slot: ChromeSlot
    let title: String
    let systemImage: String
    /// False while the action cannot succeed yet. The control stays visible and dimmed so the
    /// group does not change shape.
    let isEnabled: Bool
    let kind: Kind

    enum Kind {
        case action(() -> Void)
        case toggle(ToggleState)
        case menu([ChromeMenuSection])
        /// The system AirPlay route picker. A real `AVRoutePickerView`, never restyled, never folded.
        case routePicker
    }

    struct ToggleState {
        let isOn: Bool
        let accessibilityValue: String
        /// A side panel shown while `isOn`. Visibility is derived from `isOn`, never tracked separately.
        let reveals: LevelPanel?
        let action: () -> Void
    }

    /// Route pickers are UIKit views and cannot become menu items; everything else can.
    var canFold: Bool {
        if case .routePicker = kind { return false }
        return true
    }

    private init(id: String, slot: ChromeSlot, title: String, systemImage: String,
                 isEnabled: Bool, kind: Kind) {
        fatalError("not implemented")
    }

    static func action(id: String, slot: ChromeSlot, title: String, systemImage: String,
                       isEnabled: Bool = true, perform: @escaping () -> Void) -> ChromeControl {
        fatalError("not implemented")
    }

    static func toggle(id: String, slot: ChromeSlot, title: String, systemImage: String,
                       isOn: Bool, isEnabled: Bool = true, accessibilityValue: String,
                       reveals: LevelPanel? = nil, action: @escaping () -> Void) -> ChromeControl {
        fatalError("not implemented")
    }

    static func menu(id: String, slot: ChromeSlot, title: String, systemImage: String,
                     sections: [ChromeMenuSection]) -> ChromeControl {
        fatalError("not implemented")
    }

    /// Always `id: "media.airPlay"`, title "AirPlay". Callers decide only whether it appears.
    static func airPlay(slot: ChromeSlot = .output) -> ChromeControl {
        fatalError("not implemented")
    }
}

/// A vertical level slider revealed by a toggle. One per edge; if two open toggles claim the
/// same edge the first in list order wins and debug builds assert.
struct LevelPanel {
    enum Edge { case leading, trailing }
    let edge: Edge
    let value: Binding<Float>
    let icon: String
    var zeroIcon: String?
    var onCommit: () -> Void = {}
}

/// Menu content as values, so a menu can be folded, nested, or rendered by the system `Menu`
/// without the chrome holding arbitrary views.
struct ChromeMenuSection: Identifiable {
    var id: String { entries.first?.id ?? "" }
    let entries: [ChromeMenuEntry]
}

struct ChromeMenuEntry: Identifiable {
    let id: String
    let title: String
    var systemImage: String?
    var role: ButtonRole?
    var isSelected = false
    var isEnabled = true
    let action: () -> Void
}

/// "3 of 12". Absent when there is one item.
struct ItemPosition: Equatable {
    let index: Int
    let count: Int
    init?(index: Int, count: Int) { fatalError("not implemented") }   // nil when count <= 1
}
```

### `Vault/MediaChrome.swift`: the one overlay

```swift
import SwiftUI

/// Every piece of on-screen chrome for the media viewer: top bar, transport, timeline,
/// adjustments, and level panels.
///
/// Contracts this view owns so callers cannot get them wrong:
/// - Hidden means removed from the hierarchy, not faded to zero, so VoiceOver and hit testing
///   both see nothing while immersive.
/// - The root is a non-hit-testing clear layer. Only glass groups receive touches; taps
///   anywhere else reach the page underneath (which toggles immersive).
/// - Glass and Reduce Transparency, Reduce Motion, Dynamic Type, and colour scheme (forced
///   dark) are resolved here and in `VaultGlass`, never by callers.
/// - Every control tap and transport action calls `onInteraction` before its own action.
struct MediaChrome: View {
    struct Header {
        let title: String
        let position: ItemPosition?
    }

    let isVisible: Bool
    let header: Header
    let controls: [ChromeControl]
    /// Present for video and audio. Nil for images, which get the top bar only.
    let transport: PlaybackTransport?
    var isLandscape = false
    var onInteraction: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassNamespace

    var body: some View {
        fatalError("not implemented")
        // Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea()
        //   .allowsHitTesting(false)
        //   .background { if isVisible, transport != nil { Scrim().transition(.opacity) } }
        //   .overlay(alignment: .top)      { if isVisible { topZone.transition(motion.slide(.top)) } }
        //   .overlay                       { if isVisible, let transport {
        //                                        TransportCluster(transport:, onInteraction:)
        //                                          .transition(motion.settle) } }
        //   .overlay(alignment: .bottom)   { if isVisible, let transport { bottomZone(transport)
        //                                          .transition(motion.slide(.bottom)) } }
        //   .overlay(alignment: .leading)  { if isVisible, let panel = openPanel(.leading)  {
        //                                        LevelPanelView(panel).transition(motion.slide(.leading)) } }
        //   .overlay(alignment: .trailing) { ...same for .trailing }
        //   .animation(motion.chrome, value: isVisible)
        //   .animation(motion.panel, value: openPanelEdges)
        //   .environment(\.colorScheme, .dark)
    }

    // TODO: topZone
    //   HStack { [slot(.dismiss)] [slot(.output)]  | headerView |  [slot(.item)] }
    //   Leading and trailing columns take equal flexible width so the title stays centred.
    //   At accessibility Dynamic Type sizes (ViewThatFits), the header drops to a second line.

    // TODO: bottomZone(transport)
    //   VStack(alignment: .trailing, spacing: 10) { slot(.adjustments); TimelinePill(transport:) }
    //   .frame(maxWidth: isLandscape ? 680 : .infinity).safeAreaPadding([.horizontal, .bottom])

    /// Controls grouped by slot, list order preserved. Derived every render; the list is tiny.
    private var controlsBySlot: [ChromeSlot: [ChromeControl]] { fatalError("not implemented") }

    /// The panel revealed by the first open toggle that targets `edge`.
    private func openPanel(_ edge: LevelPanel.Edge) -> (title: String, panel: LevelPanel)? {
        fatalError("not implemented")
    }

    private var openPanelEdges: Set<LevelPanel.Edge> { fatalError("not implemented") }

    private var motion: ChromeMotion { ChromeMotion(reduceMotion: reduceMotion) }
}

/// Splits a slot's controls into those drawn inline and those folded into a trailing "More"
/// menu. Order is preserved. Non-foldable controls (route pickers) always stay inline, and
/// folding never leaves a single control in the menu (a one-item menu is just a worse button).
/// Pure, so it is unit-tested without views.
func foldChromeControls(_ controls: [ChromeControl], inlineLimit: Int)
    -> (inline: [ChromeControl], folded: [ChromeControl]) {
    fatalError("not implemented")
}

/// Every motion decision for the chrome in one place, already gated on Reduce Motion.
struct ChromeMotion {
    let reduceMotion: Bool
    /// Show/hide timing. spring(response: 0.38, dampingFraction: 0.86); Reduce Motion: easeOut 0.2.
    var chrome: Animation { fatalError("not implemented") }
    /// Panel and selection timing. spring(response: 0.3, dampingFraction: 0.82); Reduce Motion: easeOut 0.15.
    var panel: Animation { fatalError("not implemented") }
    /// Move 12pt from `edge` + opacity. Reduce Motion: opacity.
    func slide(_ edge: Edge) -> AnyTransition { fatalError("not implemented") }
    /// Scale 0.94 → 1 + opacity. Reduce Motion: opacity.
    var settle: AnyTransition { fatalError("not implemented") }
}
```

Private views inside `MediaChrome.swift` (not separate types callers can reach for):

```swift
/// One slot's controls on one glass surface.
/// 1 control → standalone glass circle. n → one capsule whose members are bare glyphs.
/// ViewThatFits(in: .horizontal) tries inlineLimit = n, n-1, … 2 via foldChromeControls,
/// so large Dynamic Type or narrow widths fold trailing controls instead of clipping.
/// On iOS 26 the surface carries vaultGlassID(slot), so circle ↔ capsule morphs.
private struct SlotGroup: View { let controls: [ChromeControl]; let onInteraction: () -> Void; let namespace: Namespace.ID }

/// Renders one control by kind. Every kind: 44×44 minimum target, `.labelStyle(.iconOnly)`,
/// `.accessibilityIdentifier(control.id)`, `.disabled(!control.isEnabled)`.
/// toggle: `.isSelected` trait, accessibilityValue, prominence `.selected` while on.
/// menu: system `Menu` with `ChromeMenuSection`s separated by `Divider`.
/// routePicker: `AirPlayRouteButton` (AVRoutePickerView, white tint, 44×44).
private struct ChromeControlButton: View { let control: ChromeControl; let role: VaultGlassButtonStyle.Role; let onInteraction: () -> Void }

/// Title + "3 of 12", combined for VoiceOver as today ("Current item", value "name, 3 of 12").
private struct HeaderView: View { let header: MediaChrome.Header }

/// Top and bottom feathering, kept from today but lighter, since glass now carries legibility.
/// Non-hit-testing, accessibility-hidden. Reduce Transparency: gradient only, darker.
private struct Scrim: View {}

/// VerticalLevelSlider placed at its edge, padded 18pt, labelled with the toggle's title.
private struct LevelPanelView: View { let title: String; let panel: LevelPanel }
```

### `Vault/PlaybackTransport.swift`: playback state with one source of truth

```swift
import AVFoundation
import Observation

/// Skip lengths that have a matching SF Symbol, so the glyph can never disagree with the seek.
enum SkipInterval: Int {
    case five = 5, ten = 10, fifteen = 15, thirty = 30
    func symbol(_ direction: SkipDirection) -> String {
        "\(rawValue).arrow.trianglehead.\(direction == .forward ? "clockwise" : "counterclockwise")"
    }
}

enum SkipDirection {
    case back, forward
    var accessibilityIdentifier: String { self == .forward ? "media.skipForward" : "media.skipBack" }
}

/// A run of skips coalesced into one badge: "+30s" after three taps.
/// `revision` changes on every tap so views can key haptics and symbol effects on it.
struct SkipBurst: Equatable {
    let direction: SkipDirection
    let totalSeconds: Int
    let revision: Int
}

/// Time, scrubbing, and skipping for one AVPlayer.
///
/// `isPlaying` is read from the player (KVO on `rate`), never written by views. The player has
/// several writers — these controls, MediaViewer's interruption and lock handling, the
/// Picture in Picture window, the system — so the player is the merge point and this model
/// only reads it (per separate-before-serializing-shared-state).
///
/// Lives for exactly one `run()`. State survives chrome hide/show because the chrome no longer
/// owns it, so the timeline reappears at the right time instead of flashing 0:00.
@MainActor @Observable
final class PlaybackTransport {
    static let skipInterval: SkipInterval = .ten

    let player: AVPlayer
    private(set) var isPlaying = false
    private(set) var duration: Double = 0
    /// What the timeline shows: the player's time, or the drag target while scrubbing,
    /// or the pending target during a skip burst.
    private(set) var position: Double = 0
    private(set) var isScrubbing = false
    /// Non-nil while a skip badge should be on screen. Expires 0.75s after the last skip.
    private(set) var skipBurst: SkipBurst?

    init(player: AVPlayer) { fatalError("not implemented") }

    /// Observes the player until the calling task is cancelled, then removes every observer.
    /// Running it twice on one instance is a no-op for the second call.
    func run() async {
        fatalError("not implemented")
        // TODO:
        // - periodic time observer every 0.2s on .main → duration, position (unless scrubbing or
        //   in a burst), isPlaying. Wrapped as an AsyncStream; onTermination hops to MainActor and
        //   removes the observer from *this* player.
        // - KVO on \.rate so pause/play from anywhere updates isPlaying at once. If delivered off
        //   main, hop with Task { @MainActor }; on main, MainActor.assumeIsolated.
        // - On exit, cancel the burst expiry task.
    }

    /// Restarts from zero when resuming a finished item.
    func togglePlayback() { fatalError("not implemented") }

    /// Seeks by the interval from the displayed position during a burst (AVPlayer seeks are
    /// async, so currentTime() would be stale on rapid taps). Precise seek. Rate untouched.
    func skip(_ direction: SkipDirection) { fatalError("not implemented") }

    /// Pauses and remembers whether playback was running.
    func beginScrub() { fatalError("not implemented") }
    /// Coarse seek (±0.15s tolerance) to keep the preview responsive.
    func scrub(to seconds: Double) { fatalError("not implemented") }
    /// Exact seek to the last target; resumes only if playback was running before.
    func endScrub() { fatalError("not implemented") }
}
```

### `Vault/TransportCluster.swift`

```swift
import SwiftUI

/// Skip back, play/pause, skip forward as three glass circles on the picture.
///
/// The skip badge is an overlay on the skip button that caused it, lifted above the circle.
/// It moves with its button, mirrors with the HStack in right-to-left, and scales with Dynamic
/// Type, so there is no hand-computed offset to keep in sync with button sizes.
struct TransportCluster: View {
    let transport: PlaybackTransport
    let onInteraction: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var playSide = 84
    @ScaledMetric(relativeTo: .title2) private var skipSide = 64
    @ScaledMetric(relativeTo: .largeTitle) private var playSymbol = 34
    @ScaledMetric(relativeTo: .title2) private var skipSymbol = 28

    var body: some View {
        fatalError("not implemented")
        // VaultGlassGroup(spacing: 28) {
        //   HStack(spacing: 28) { skipButton(.back); playButton; skipButton(.forward) }
        // }
        // Sizes capped at 1.4× so accessibility sizes do not push skip buttons off a portrait screen.
    }

    // TODO: playButton
    //   Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill")
    //   .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace.downUp))
    //   .buttonStyle(VaultGlassButtonStyle(role: .standalone)).frame(playSide²)
    //   .accessibilityIdentifier("media.playPause")

    // TODO: skipButton(direction)
    //   Button(localized "Skip back/forward \(n) seconds", systemImage: interval.symbol(direction))
    //   .symbolEffect(.rotate.byLayer, value: revision(for: direction))   // skipped under Reduce Motion
    //   .overlay(alignment: .top) { if burst?.direction == direction { SkipBadge(burst) } }
    //   .sensoryFeedback(.impact(weight: .light), trigger: burst?.revision)
    //   .accessibilityIdentifier(direction.accessibilityIdentifier)
}

/// "+30s" / "−20s" on a small glass capsule. Rises 14pt and fades in; numeric content
/// transition as the total grows. Reduce Motion: fades in place. Accessibility-hidden: the
/// position change is announced by the timeline's value.
private struct SkipBadge: View { let burst: SkipBurst }
```

### `Vault/TimelinePill.swift`

```swift
import SwiftUI

/// Elapsed time, the seek track, and remaining time on one glass capsule.
///
/// The visual is custom (thin track, no thumb, thickens while dragging) and the accessibility
/// element is a real `Slider` via `.accessibilityRepresentation`, so VoiceOver, Voice Control,
/// and Full Keyboard Access get system behaviour for free.
struct TimelinePill: View {
    let transport: PlaybackTransport

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        fatalError("not implemented")
        // HStack { elapsed | track | "−" + remaining }   (accessibility sizes: labels above track,
        //   surface becomes a rounded rectangle)
        // .vaultGlass(Capsule(), interactive: true)
        // track: 4pt capsule, white fill to progress, white 30% remainder; 10pt while scrubbing
        //   (instant under Reduce Motion). DragGesture(minimumDistance: 0) on a 44pt-tall hit area:
        //   first change → beginScrub, changes → scrub(to:), end → endScrub. Fraction flipped in RTL
        //   to match today's Slider.
        // .accessibilityRepresentation { Slider(value:in:onEditingChanged:) { Text("Playback position") } }
        // .accessibilityValue("\(elapsed) of \(total)") .accessibilityHint(...) unchanged
        // .accessibilityIdentifier("media.playbackPosition")
    }
}
```

### Changes to existing files

```swift
// Vault/VerticalLevelSlider.swift: same API, glass track.
//   Capsule().fill(.ultraThinMaterial)  →  .vaultGlass(Capsule())
//   fill theme.vaultAccent              →  .white (monochrome, matches examples)
//   rim stroke removed (VaultGlass draws it)

// Vault/AirPlayRouteButton.swift: unchanged contract (AVRoutePickerView, "media.airPlay").
//   activeTint stays theme.vaultAccent (see open questions).

// Vault/MediaViewer.swift
//   delete: topBar, playbackAccessories, the four chrome overlays, isVideoPlaying (+ all its writes)
//   add:    transport state + task, chromeControls, itemMenuSections
```

---

## 3. Module map

| File | Status | Owns |
|---|---|---|
| `Design/VaultGlass.swift` | new | `vaultGlass`, `vaultGlassID`, `vaultGlassMaterializes`, `VaultGlassGroup`, `VaultGlassButtonStyle`. The only `#available(iOS 26, *)` in the feature. |
| `Vault/ChromeControl.swift` | new | `ChromeSlot`, `ChromeControl` (+ factories), `LevelPanel`, `ChromeMenuSection`, `ChromeMenuEntry`, `ItemPosition` |
| `Vault/MediaChrome.swift` | new | `MediaChrome`, `ChromeMotion`, `foldChromeControls`, private `SlotGroup`, `ChromeControlButton`, `HeaderView`, `Scrim`, `LevelPanelView` |
| `Vault/PlaybackTransport.swift` | new | `PlaybackTransport`, `SkipInterval`, `SkipDirection`, `SkipBurst` |
| `Vault/TransportCluster.swift` | new | `TransportCluster`, private `SkipBadge` |
| `Vault/TimelinePill.swift` | new | `TimelinePill` |
| `Vault/VideoPlaybackControls.swift` | **deleted** | split into transport model, cluster, timeline |
| `Vault/MediaViewer.swift` | modified | builds `chromeControls`, owns `transport` lifetime; loses ~200 lines of chrome |
| `Vault/VerticalLevelSlider.swift` | modified | glass track, white fill |
| `Vault/AirPlayRouteButton.swift` | unchanged | |
| `Tests/ChromeControlTests.swift` | new | `foldChromeControls` (route picker never folds, no one-item menu, order kept), id uniqueness, `ItemPosition` |
| `Tests/PlaybackTransportTests.swift` | new | burst coalescing, scrub resume rule, finished-item restart, `run()` cancellation removes observer |

Tracing a tap: `MediaViewer.chromeControls` → `MediaChrome` (`SlotGroup` → `ChromeControlButton`) → `VaultGlass`. Three files.
Tracing time: `PlaybackTransport` → `TimelinePill`. Two files.

Layout (portrait / landscape share it; landscape caps the bottom zone at 680pt):

```
┌──────────────────────────────────────────────┐
│ (✕) (⧉ ▭▲)        Title          (…)         │  .dismiss  .output   header   .item
│                    3 of 12                   │
│                                              │
│[☀]         (↺10)   ( ❚❚ )   (↻10)         [🔊]│  panels at edges when toggled
│                                              │
│                              (☀  🔊  ⤢)      │  .adjustments capsule, trailing
│ ( 0:11 ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ −3:49 ) │  TimelinePill
└──────────────────────────────────────────────┘
```

---

## 4. Rationale

### Problem

FileSafe's vault video chrome is a custom SwiftUI overlay over an `AVPlayerLayer`. It has to stay
custom: decryption, screen-capture protection, the app's own Picture in Picture controller, and
the brightness slider all rule out `AVPlayerViewController`. The visual target is the system
player's Liquid Glass look: circular frosted transport, capsule groups, a pill timeline, thin
rims, monochrome glyphs. It has to ship on an iOS 18 deployment with real Liquid Glass on iOS 26.
What makes the shape non-obvious is that the current chrome is spread across two files with
duplicated policy. `MediaViewer` checks `!isImmersive` in four overlays. `isPlaying` is written
both by the controls (through a binding) and by `MediaViewer` (interruptions, lock, player
change), while the Picture in Picture window changes the player's rate behind both. The skip
badge position is hand-computed from button sizes and mirrored for right-to-left by hand. Extra
buttons live in a horizontal `ScrollView` that hides controls off-screen. Contracts to keep:
hidden chrome is removed from the hierarchy; nothing full-screen hit-tests; `media.*`
identifiers; AirPlay as a real `AVRoutePickerView` that cannot be restyled; Picture in Picture
stays visible while disabled; audio reuses the same transport with volume only; auto-hide is
suspended under VoiceOver.

### Usage (caller's view)

See section 1. In short: `MediaViewer` passes `isVisible`, a header, a `[ChromeControl]` list,
and an optional `PlaybackTransport`. Adding a button is one factory call with a semantic slot.
The transport's lifetime is a `.task(id:)` keyed on the player.

### Shape

**Data first.** The chrome's content is `[ChromeControl]`: a value with `id`, `slot`, `title`,
`systemImage`, `isEnabled`, and a closed `Kind` (`action`, `toggle`, `menu`, `routePicker`).
Everything visual is derived from that list by `MediaChrome`:

- *Grouping* is `slot`. *Shape* is `count == 1 ? circle : capsule`. A slot that gains a second
  control becomes a capsule with no layout edit, and on iOS 26 it morphs via `glassEffectID`.
- *Overflow* is `foldChromeControls`, a pure function driven by `ViewThatFits`. This replaces the
  scrolling row, which hid controls instead of telling the user they exist.
- *Panels* are derived from `ToggleState.isOn` + `reveals`. The side slider cannot be open while
  its toggle reads off, because there is no second flag to disagree.
- *Visibility* is one `isVisible` argument applied once to every zone.

**Single source of truth per invariant** (per single-source-of-truth): one control list, one
immersive gate, one place mapping slots to positions, one motion policy (`ChromeMotion`), one
glass primitive (`VaultGlass`), and `isPlaying` read from the player.

**Shared state** (per separate-before-serializing-shared-state): the player's rate has at least
four writers. Instead of serialising writes through a binding, every writer writes the player
and `PlaybackTransport` reads it through KVO. `MediaViewer` stops writing a mirror of it.

**Encode invariants in types** (per encode-lessons-in-structure):
- `SkipInterval` only admits lengths with an SF Symbol, and the glyph is derived from it, so
  the "change these together" comment goes away.
- `ChromeControl.airPlay()` fixes the identifier and kind; `.routePicker` cannot fold into a menu.
- Factories with a private memberwise init mean a toggle always has an accessibility value.
- Menu content is values (`ChromeMenuEntry`), not views, which is what makes folding possible.

**Boundary discipline**: the AVFoundation surface (time observers, CMTime, seek tolerances,
rate KVO) stays inside `PlaybackTransport`. Views see seconds and booleans. iOS 26 APIs stay
inside `VaultGlass`.

**Idempotent lifetime** (per make-operations-idempotent): `run()` attaches on entry and detaches
on cancellation. Changing players, leaving the viewer, or SwiftUI re-running the task all go
through the same path, with no `invalidate()` to forget. Because the model outlives chrome
visibility, toggling immersive no longer detaches and reattaches the time observer.

**Interface depth.** `MediaChrome` exposes one initialiser with six arguments. Behind it:
slot→position mapping, grouping, circle/capsule choice and morph, overflow folding, panel
placement, scrim, hit-test discipline, interaction reporting, per-zone transitions, Reduce
Motion and Reduce Transparency, Dynamic Type relayout, forced dark appearance, and the iOS
18/26 split. `ChromeControl` exposes four factories. `PlaybackTransport` exposes five methods
and five read-only properties and hides observer lifecycle, scrub pause/resume, burst
coalescing, finished-item restart, and seek tolerances. A caller adding a button learns none
of this.

**Animation** lives in two places only: `ChromeMotion` (zone transitions, panel timing) and
`VaultGlassButtonStyle` (press). Both read Reduce Motion themselves.

| Moment | Default | Reduce Motion |
|---|---|---|
| Chrome show/hide | top slides 12pt from above, bottom from below, transport settles 0.94→1, panels from their edge; all with opacity; iOS 26 glass materialises | opacity only, 0.2s |
| Press | glyph + surface scale 0.9, slight brighten, spring; iOS 26 interactive glass | dim to 70%, no scale |
| Play ↔ pause | symbol replace, down-up | instant swap |
| Skip | glyph rotates by layer in its direction; badge rises from its own button; total counts up; light haptic | badge fades in place; haptic kept |
| Scrub | track thickens 4→10pt, times brighten | instant thickness change |
| Toggle | selected fill cross-fades; panel slides from its edge | fade |
| Slot gains/loses a control | circle ↔ capsule morph (26), frame animates (18) | fade |

**What it deliberately does not do:** accept arbitrary views as controls; restyle the AirPlay
glyph; use a real toolbar or navigation bar (hiding one changes the safe area and resizes the
video, as the existing comment explains); fade hidden chrome instead of removing it; give the
caller any material, shape, or animation parameter.

**Red-flag screen.**
- Shallow module: no. One call builds the chrome; callers never coordinate methods.
- Information leakage: the `#available` split, the slot→position map, and AVFoundation types
  each live in one file.
- Temporal decomposition: no load/transform/render stages. Modules are split by knowledge
  (glass, manifest, layout, playback).
- Pass-through: `TransportCluster` and `TimelinePill` add layout and gesture policy; they do not forward.
- Split ownership: removed. `isPlaying` had two writers plus the player; now it has one reader.
- Two ways: `PlaybackAccessory`, `topBar`, and `VideoPlaybackControls` are deleted in the same
  change, and direct `.ultraThinMaterial` in chrome is replaced by `vaultGlass`.
- Importable internals: partly mitigated. Per-control views are `private` in `MediaChrome.swift`.
  `TransportCluster` and `TimelinePill` are internal because they live in their own files, and
  this single app target has no module boundary to hide them behind.
- Hand-synced list: removed. Four immersive checks become one; skip glyph and interval are
  derived; panel visibility is derived from the toggle.

### Synthesis decision

Filled by arena.

### Tradeoffs accepted

- We accept a closed set of control kinds (no custom views in the chrome) in exchange for
  derived grouping, folding into menus, enforced identifiers, and uniform press and disabled
  behaviour. A truly bespoke control means adding a `Kind` case, which is deliberate friction.
- We accept moving playback state into a model owned by `MediaViewer` (a larger diff than a
  repaint) in exchange for one source of truth for `isPlaying`, time that survives
  immersive toggles, and testable skip and scrub logic.
- We accept a hand-built timeline (more code than `Slider`) in exchange for the pill look with
  a thickening track, with a real `Slider` kept as the accessibility representation.
- We accept that iOS 18–25 gets material + rim and no morphing, in exchange for one primitive
  that can never compile-break the deployment target.
- We accept rebuilding the control array on every `MediaViewer` render. The values are small, and
  closures make them non-`Equatable`, so SwiftUI diffs the chrome on each pass. This is the same
  cost as today's `playbackAccessories`.
- We accept `TransportCluster` and `TimelinePill` being reachable from anywhere in the app,
  because a single app target cannot enforce module privacy and a 900-line single file would
  be worse.
- We accept that toggle actions stop wrapping `withAnimation` for chrome effects. The chrome
  animates its own panels and selection, so a caller adding a toggle cannot forget.

### Alternatives considered

- **Restyle in place** (shared glass modifier applied to the existing rows): smallest diff, but
  keeps four immersive gates, the scroll row that hides buttons, the hand-computed badge offset,
  and the split `isPlaying`. Callers still own layout, so every new button is a layout edit. It
  exposes more and hides less.
- **Positional slots** (`.topLeading`, `.bottomTrailing`, …): same mechanics, but the caller
  chooses coordinates instead of meaning. Moving the output group to the bottom in landscape
  would then mean editing every control. Semantic slots keep that decision in one switch.
- **Result-builder DSL** (`MediaChrome { Slot(.output) { PiPButton(); AirPlayButton() } }`):
  flexible and familiar, but the content is opaque views. The chrome can't fold them into a
  menu, can't enforce identifiers or press styles, and every caller can paint its own glass.
  It's a wide surface that hides little.
- **Wrap `AVPlayerViewController`** for free system Liquid Glass: rejected by the grounding.
  It conflicts with the custom Picture in Picture controller and capture protection, and iOS
  has no supported way to add the brightness, fit/fill, or future custom buttons to its transport bar.
- **Keep transport state in the view** with only the visuals redesigned: loses time across
  immersive toggles (observer reattaches, 0:00 flash) and keeps two writers of `isPlaying`.

### Open questions and risks

- Should dismiss become an `xmark` circle at top leading, as in both example images, with the
  options menu moving to top trailing? That swaps today's positions and needs a new localized
  "Close" string (via `scripts/generate_localizable.py`). Or should "Done" stay as a text capsule
  at top trailing in `.dismiss`, with the slot mapped there?
- Selected toggles are monochrome (white fill, dark glyph) to match the examples. Is losing
  `theme.vaultAccent` on toggles acceptable? Should AirPlay's active tint also go white, or
  keep the accent because the system draws active AirPlay in colour?
- Should the trailing time show remaining (`−3:49`, as in the examples and system player)
  instead of total? The accessibility value stays "x of y" either way.
- Does `AVPlayer` deliver `rate` KVO on the main thread in every case we hit (stalls, item end,
  PiP window controls)? The sketch hops when it doesn't, but a test should confirm `isPlaying`
  updates before the auto-hide key is read.
- Should the timeline keep flipping in right-to-left like today's `Slider`, or stay
  left-to-right like the system player?
- Is `ViewThatFits` over n−1 candidate capsules fast enough on every render with six or more
  controls, or should `foldChromeControls` take a measured width from a `Layout` instead?
- There is one frame after a player change where `transport` still points at the old player.
  Should `MediaChrome` receive `transport` only when `transport.player === activePlayer`?
- Should the title move to bottom leading above the timeline for video, as in example 1? This
  design keeps it top centre because images share the top bar.

### Next implementation step

Build `Design/VaultGlass.swift` with iOS 18 and iOS 26 previews of a circle, a capsule, a
selected member, and Reduce Transparency, because every other surface renders through it.

---

## 5. Alternatives I considered and rejected (short list)

1. **Repaint the current layout** with a shared glass modifier. It keeps duplicated immersive
   gates, the hiding scroll row, the hand-computed badge geometry, and split `isPlaying`.
2. **Positional slot enum.** It puts screen coordinates in every call site; orientation-specific
   placement then needs per-control edits.
3. **ViewBuilder slot DSL.** Opaque views can't fold into menus or carry enforced identifiers,
   and callers can paint their own glass.
4. **`AVPlayerViewController` + `contentOverlayView`.** It conflicts with the custom Picture in
   Picture controller and capture protection, and iOS gives no custom transport items.
5. **Separate `TopBar` and `PlayerControls` overlays restyled independently.** This keeps two
   visibility gates and two places that decide where buttons go; PiP and AirPlay would still
   be "accessories" in the bottom row, unlike both example images.
6. **Horizontal glass volume slider at top trailing** (as in the examples) instead of the
   vertical side panels. Rejected for this pass: brightness has no counterpart in the examples,
   and the brief keeps the side sliders. `LevelPanel.Edge` could grow a `.topTrailing` later.
