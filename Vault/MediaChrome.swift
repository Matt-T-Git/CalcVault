import SwiftUI
import AVFoundation

/// Every piece of on-screen chrome for the media viewer.
///
/// Hidden chrome is removed from the hierarchy, so VoiceOver and hit testing see nothing while
/// the picture is immersive. The root does not take touches. Only the glass controls do, and a
/// tap on the picture reaches the page underneath.
struct MediaChrome: View {
    struct Header {
        let title: String
        let position: ItemPosition?
    }

    let isVisible: Bool
    let header: Header
    let controls: [ChromeControl]
    let transport: PlaybackTransport?
    var isLandscape = false
    var onInteraction: () -> Void = {}
    /// Fired when a chrome `Menu` (options or overflow) opens or closes, so auto-hide can wait.
    var onMenuPresentationChange: (Bool) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassNamespace

    var body: some View {
        let motion = ChromeMotion(reduceMotion: reduceMotion)
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .background {
                if isVisible, transport != nil {
                    Scrim().transition(.opacity)
                }
            }
            .overlay(alignment: .top) {
                if isVisible {
                    TopBar(
                        manifest: manifest,
                        header: header,
                        isLandscape: isLandscape,
                        onInteraction: onInteraction,
                        namespace: glassNamespace
                    )
                    .transition(motion.slide(.top))
                }
            }
            .overlay {
                if isVisible, let transport {
                    TransportCluster(transport: transport, onInteraction: onInteraction)
                        .transition(motion.settle)
                }
            }
            .overlay(alignment: .bottom) {
                if isVisible, let transport {
                    BottomZone(
                        manifest: manifest,
                        transport: transport,
                        isLandscape: isLandscape,
                        onInteraction: onInteraction,
                        namespace: glassNamespace
                    )
                    .transition(motion.slide(.bottom))
                }
            }
            .overlay(alignment: .bottomLeading) {
                if isVisible, let open = manifest.panels[.leading] {
                    LevelPanelView(title: open.title, panel: open.panel)
                        .padding(.leading, 18)
                        .padding(.bottom, isLandscape ? 88 : 96)
                        .modifier(PortraitBottomSafeArea(enabled: !isLandscape))
                        .transition(motion.slide(.leading))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isVisible, let open = manifest.panels[.trailing] {
                    LevelPanelView(title: open.title, panel: open.panel)
                        .padding(.trailing, 18)
                        .padding(.bottom, isLandscape ? 88 : 96)
                        .modifier(PortraitBottomSafeArea(enabled: !isLandscape))
                        .transition(motion.slide(.trailing))
                }
            }
            .animation(motion.chrome, value: isVisible)
            .animation(motion.panel, value: manifest.openEdges)
            .environment(\.colorScheme, .dark)
            .environment(\.reportChromeMenuPresentation, onMenuPresentationChange)
    }

    private var manifest: ChromeManifest {
        let built = ChromeManifest(controls)
        assert(
            built.conflicts.isEmpty,
            "Chrome dropped \(built.conflicts.map(\.rawValue).joined(separator: ", "))"
        )
        return built
    }
}

private enum ZoneMap {
    static let topLeading: [ChromeSlot] = [.dismiss, .output]
    static let topTrailing: [ChromeSlot] = [.item]
    static let bottomSlots: [ChromeSlot] = [.adjustments]
    static let bottomOnTrailingEdge = true
}

struct ChromeMotion {
    enum Edge {
        case top, bottom, leading, trailing
    }

    let reduceMotion: Bool

    var chrome: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.86)
    }

    var panel: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.82)
    }

    func slide(_ edge: Edge) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        switch edge {
        case .top:
            return .offset(y: -12).combined(with: .opacity)
        case .bottom:
            return .offset(y: 12).combined(with: .opacity)
        case .leading:
            return .offset(x: -12).combined(with: .opacity)
        case .trailing:
            return .offset(x: 12).combined(with: .opacity)
        }
    }

    var settle: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .scale(scale: 0.94).combined(with: .opacity)
    }
}

private struct TopBar: View {
    let manifest: ChromeManifest
    let header: MediaChrome.Header
    let isLandscape: Bool
    let onInteraction: () -> Void
    let namespace: Namespace.ID

    var body: some View {
        Group {
            if isLandscape {
                HStack(alignment: .center, spacing: 0) {
                    leadingCluster
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HeaderView(header: header)
                        .layoutPriority(1)
                    trailingCluster
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                // Portrait: keep the glass buttons on one row and put the title underneath so
                // long names never squeeze Close or Options.
                VStack(spacing: 6) {
                    HStack(alignment: .center, spacing: 0) {
                        leadingCluster
                            .frame(maxWidth: .infinity, alignment: .leading)
                        trailingCluster
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    HeaderView(header: header)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .safeAreaPadding(.top)
    }

    private var leadingCluster: some View {
        SlotCluster(
            slots: ZoneMap.topLeading,
            manifest: manifest,
            onInteraction: onInteraction,
            namespace: namespace
        )
    }

    private var trailingCluster: some View {
        SlotCluster(
            slots: ZoneMap.topTrailing,
            manifest: manifest,
            onInteraction: onInteraction,
            namespace: namespace
        )
    }
}

private struct SlotCluster: View {
    let slots: [ChromeSlot]
    let manifest: ChromeManifest
    let onInteraction: () -> Void
    let namespace: Namespace.ID

    var body: some View {
        let groups = slots.compactMap { slot -> (ChromeSlot, [ChromeControl])? in
            let controls = manifest.controls(in: slot)
            return controls.isEmpty ? nil : (slot, controls)
        }
        if !groups.isEmpty {
            VaultGlassGroup(spacing: 8) {
                HStack(spacing: 16) {
                    ForEach(groups, id: \.0) { slot, controls in
                        SlotGroup(
                            slot: slot,
                            controls: controls,
                            capacity: controls.count,
                            onInteraction: onInteraction,
                            namespace: namespace,
                            containsGlassGroup: false
                        )
                    }
                }
            }
        }
    }
}

private struct HeaderView: View {
    let header: MediaChrome.Header

    var body: some View {
        VStack(spacing: 1) {
            Text(header.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
            if let position = header.position {
                Text(position.label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.72))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current item")
        .accessibilityValue(value)
    }

    private var value: String {
        if let position = header.position {
            return "\(header.title), \(position.label)"
        }
        return header.title
    }
}

private struct BottomZone: View {
    let manifest: ChromeManifest
    let transport: PlaybackTransport
    let isLandscape: Bool
    let onInteraction: () -> Void
    let namespace: Namespace.ID

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AccessoryRow(
                manifest: manifest,
                onInteraction: onInteraction,
                namespace: namespace
            )
            TimelinePill(transport: transport, onInteraction: onInteraction)
        }
        .padding(.bottom, 16)
        .frame(maxWidth: isLandscape ? 680 : .infinity)
        .safeAreaPadding(.horizontal)
        // Portrait keeps the home-indicator pad. Landscape uses the fixed inset above so the
        // seek bar can sit on the physical bottom edge once system overlays are hidden.
        .modifier(PortraitBottomSafeArea(enabled: !isLandscape))
    }
}

private struct PortraitBottomSafeArea: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.safeAreaPadding(.bottom)
        } else {
            content
        }
    }
}

/// Bottom slots. Width decides when a slot without a route picker folds.
/// A route picker is never measured with `ViewThatFits`, which would build a second
/// `AVRoutePickerView` for every candidate.
private struct AccessoryRow: View {
    let manifest: ChromeManifest
    let onInteraction: () -> Void
    let namespace: Namespace.ID

    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44
    @State private var availableWidth: CGFloat?

    private var diameter: CGFloat { min(max(side, 44), 44 * 1.4) }

    var body: some View {
        let groups = ZoneMap.bottomSlots.map { ($0, manifest.controls(in: $0)) }.filter { !$0.1.isEmpty }
        if !groups.isEmpty {
            HStack(spacing: 16) {
                if ZoneMap.bottomOnTrailingEdge {
                    Spacer(minLength: 0)
                }
                ForEach(groups, id: \.0) { slot, controls in
                    SlotGroup(
                        slot: slot,
                        controls: controls,
                        capacity: capacity(for: slot, controls: controls, among: groups),
                        onInteraction: onInteraction,
                        namespace: namespace
                    )
                }
                if !ZoneMap.bottomOnTrailingEdge {
                    Spacer(minLength: 0)
                }
            }
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: AccessoryWidthKey.self, value: proxy.size.width)
                }
            }
            .onPreferenceChange(AccessoryWidthKey.self) { availableWidth = $0 }
        }
    }

    private func capacity(
        for slot: ChromeSlot,
        controls: [ChromeControl],
        among groups: [(ChromeSlot, [ChromeControl])]
    ) -> Int {
        guard controls.contains(where: \.canFold), controls.count > 2, let availableWidth else {
            return controls.count
        }
        let others = groups
            .filter { $0.0 != slot }
            .reduce(CGFloat(0)) { total, group in
                total + SlotFace.width(controls: group.1, capacity: group.1.count, diameter: diameter)
            }
        let gaps = CGFloat(max(groups.count - 1, 0)) * 16
        let room = availableWidth - others - gaps
        for candidate in stride(from: controls.count, through: 2, by: -1) {
            if SlotFace.width(controls: controls, capacity: candidate, diameter: diameter) <= room {
                return candidate
            }
        }
        return 2
    }
}

private struct AccessoryWidthKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

private struct SlotGroup: View {
    let slot: ChromeSlot
    let controls: [ChromeControl]
    let capacity: Int
    let onInteraction: () -> Void
    let namespace: Namespace.ID
    var containsGlassGroup = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44

    private var diameter: CGFloat { min(max(side, 44), 44 * 1.4) }

    var body: some View {
        let split = foldChromeControls(controls, capacity: capacity)
        let face = SlotFace(
            slot: slot,
            inline: split.inline,
            folded: split.folded,
            diameter: diameter,
            onInteraction: onInteraction
        )
        .vaultGlassID(slot, in: namespace)
        Group {
            if containsGlassGroup {
                VaultGlassGroup(spacing: 8) { face }
            } else {
                face
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.82), value: split.folded.count)
    }
}

private struct SlotFace: View {
    let slot: ChromeSlot
    let inline: [ChromeControl]
    let folded: [ChromeControl]
    let diameter: CGFloat
    let onInteraction: () -> Void

    var body: some View {
        if inline.count == 1, folded.isEmpty, let only = inline.first {
            ChromeControlButton(
                control: only,
                role: .standalone,
                diameter: diameter,
                onInteraction: onInteraction
            )
        } else {
            HStack(spacing: 0) {
                ForEach(inline) { control in
                    ChromeControlButton(
                        control: control,
                        role: .member,
                        diameter: diameter,
                        onInteraction: onInteraction
                    )
                }
                if !folded.isEmpty {
                    MoreMenu(slot: slot, controls: folded, diameter: diameter, onInteraction: onInteraction)
                }
            }
            .padding(.horizontal, 4)
            .vaultGlass(Capsule(), interactive: true)
        }
    }

    static func width(controls: [ChromeControl], capacity: Int, diameter: CGFloat) -> CGFloat {
        guard !controls.isEmpty else { return 0 }
        let split = foldChromeControls(controls, capacity: capacity)
        let rendered = split.inline.count + (split.folded.isEmpty ? 0 : 1)
        if rendered <= 1 { return diameter }
        return CGFloat(rendered) * diameter + 8
    }
}

private struct ChromeControlButton: View {
    let control: ChromeControl
    let role: VaultGlassButtonStyle.Role
    let diameter: CGFloat
    let onInteraction: () -> Void

    @Environment(\.calcTheme) private var theme

    var body: some View {
        Group {
            switch control.kind {
            case .action(let perform):
                glyphButton(systemImage: control.systemImage, prominence: .regular) {
                    onInteraction()
                    perform()
                }
            case .toggle(let state):
                glyphButton(
                    systemImage: control.systemImage,
                    prominence: state.isOn ? .selected : .regular
                ) {
                    onInteraction()
                    state.action()
                }
                .accessibilityValue(state.accessibilityValue)
                .accessibilityAddTraits(state.isOn ? .isSelected : [])
            case .menu(let sections):
                Menu {
                    MenuPresentationProbe()
                    ChromeMenuContent(sections: sections, onInteraction: onInteraction)
                } label: {
                    Image(systemName: control.systemImage)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Circle())
                }
                .buttonStyle(VaultGlassButtonStyle(role: role))
                .accessibilityLabel(control.title)
                .accessibilityInputLabels([control.title])
            case .routePicker:
                AirPlayRouteButton(activeTint: theme.vaultAccent)
            }
        }
        .font(.system(size: diameter * 0.42, weight: .semibold))
        .labelStyle(.iconOnly)
        .frame(width: diameter, height: diameter)
        .disabled(!control.isEnabled)
        .modifier(ControlIdentifier(rawValue: identifier))
        .accessibilityShowsLargeContentViewer()
    }

    /// The route picker already publishes `media.airPlay` from its `AVRoutePickerView`.
    /// A second identifier on the wrapper would hide that element.
    private var identifier: String? {
        if case .routePicker = control.kind { return nil }
        return control.id.rawValue
    }

    private func glyphButton(
        systemImage: String,
        prominence: VaultGlassProminence,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
        }
        .buttonStyle(VaultGlassButtonStyle(role: role, prominence: prominence))
        .accessibilityLabel(control.title)
        .accessibilityInputLabels([control.title])
    }
}

private struct ControlIdentifier: ViewModifier {
    let rawValue: String?

    func body(content: Content) -> some View {
        if let rawValue {
            content.accessibilityIdentifier(rawValue)
        } else {
            content
        }
    }
}

private struct MoreMenu: View {
    let slot: ChromeSlot
    let controls: [ChromeControl]
    let diameter: CGFloat
    let onInteraction: () -> Void

    var body: some View {
        Menu {
            MenuPresentationProbe()
            ForEach(controls) { control in
                foldedControl(control)
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(.white)
                .frame(width: diameter, height: diameter)
                .contentShape(Circle())
        }
        .buttonStyle(VaultGlassButtonStyle(role: .member))
        .accessibilityLabel("More")
        .accessibilityInputLabels([String(localized: "More")])
        .accessibilityIdentifier(PlaybackControlID.more(slot).rawValue)
    }

    @ViewBuilder
    private func foldedControl(_ control: ChromeControl) -> some View {
        switch control.kind {
        case .action(let perform):
            Button(control.title, systemImage: control.systemImage) {
                onInteraction()
                perform()
            }
            .disabled(!control.isEnabled)
        case .toggle(let state):
            Button(control.title, systemImage: control.systemImage) {
                onInteraction()
                state.action()
            }
            .disabled(!control.isEnabled)
            .accessibilityValue(state.accessibilityValue)
            .accessibilityAddTraits(state.isOn ? .isSelected : [])
        case .menu(let sections):
            Menu(control.title, systemImage: control.systemImage) {
                MenuPresentationProbe()
                ChromeMenuContent(sections: sections, onInteraction: onInteraction)
            }
        case .routePicker:
            EmptyView()
        }
    }
}

private struct ChromeMenuContent: View {
    let sections: [ChromeMenuSection]
    let onInteraction: () -> Void

    var body: some View {
        ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
            if index > 0 {
                Divider()
            }
            ForEach(section.entries) { entry in
                Button(entry.title, systemImage: entry.systemImage) {
                    onInteraction()
                    entry.action()
                }
            }
        }
    }
}

private enum ChromeMenuPresentationKey: EnvironmentKey {
    // No-op default; real reporter is installed by MediaChrome for the viewer session.
    nonisolated(unsafe) static let defaultValue: (Bool) -> Void = { _ in }
}

extension EnvironmentValues {
    fileprivate var reportChromeMenuPresentation: (Bool) -> Void {
        get { self[ChromeMenuPresentationKey.self] }
        set { self[ChromeMenuPresentationKey.self] = newValue }
    }
}

/// Lives inside `Menu` content so appear / disappear tracks when the system menu is open.
private struct MenuPresentationProbe: View {
    @Environment(\.reportChromeMenuPresentation) private var report

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onAppear { report(true) }
            .onDisappear { report(false) }
    }
}

private struct Scrim: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if !reduceTransparency {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0),
                                .init(color: .white.opacity(0.35), location: 0.12),
                                .init(color: .clear, location: 0.28),
                                .init(color: .clear, location: 0.62),
                                .init(color: .white.opacity(0.4), location: 0.78),
                                .init(color: .white, location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
            }
            LinearGradient(stops: darkeningStops, startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var darkeningStops: [Gradient.Stop] {
        let top = reduceTransparency ? 0.62 : 0.32
        let bottom = reduceTransparency ? 0.75 : 0.38
        return [
            .init(color: .black.opacity(top), location: 0),
            .init(color: .clear, location: 0.26),
            .init(color: .clear, location: 0.64),
            .init(color: .black.opacity(bottom), location: 1)
        ]
    }
}

private struct LevelPanelView: View {
    let title: String
    let panel: LevelPanel

    var body: some View {
        VerticalLevelSlider(
            value: panel.value,
            icon: panel.icon,
            zeroIcon: panel.zeroIcon,
            accessibilityTitle: title,
            onCommit: panel.onCommit
        )
    }
}

#if DEBUG
private struct MediaChromePreview: View {
    @State private var transport = PlaybackTransport(player: AVPlayer())

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.95, green: 0.62, blue: 0.28),
                    Color(red: 0.42, green: 0.25, blue: 0.62),
                    .teal
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            MediaChrome(
                isVisible: true,
                header: MediaChrome.Header(
                    title: "Hijack",
                    position: ItemPosition(index: 2, count: 12)
                ),
                controls: [
                    .action(id: .close, slot: .dismiss, title: "Close", systemImage: "xmark") {},
                    .toggle(
                        id: .pictureInPicture,
                        slot: .output,
                        title: "Picture in Picture",
                        systemImage: "pip.enter",
                        isOn: false,
                        isEnabled: false,
                        accessibilityValue: "Off"
                    ) {},
                    .airPlay(),
                    .menu(
                        id: .options,
                        slot: .item,
                        title: "Item options",
                        systemImage: "ellipsis",
                        sections: []
                    ),
                    .toggle(
                        id: .brightness,
                        slot: .adjustments,
                        title: "Brightness",
                        systemImage: "sun.max.fill",
                        isOn: false,
                        accessibilityValue: "Hidden"
                    ) {},
                    .toggle(
                        id: .volume,
                        slot: .adjustments,
                        title: "Volume",
                        systemImage: "speaker.wave.2.fill",
                        isOn: true,
                        accessibilityValue: "80 percent"
                    ) {},
                    .toggle(
                        id: .fitFill,
                        slot: .adjustments,
                        title: "Fill Screen",
                        systemImage: "arrow.up.left.and.arrow.down.right",
                        isOn: false,
                        accessibilityValue: "Fit"
                    ) {}
                ],
                transport: transport
            )
        }
        .task {
            await transport.run()
        }
    }
}

#Preview("Playback chrome") {
    MediaChromePreview()
}

#Preview("Playback chrome — Landscape", traits: .landscapeLeft) {
    MediaChromePreview()
}
#endif
