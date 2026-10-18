import SwiftUI

/// Every piece of on-screen chrome for the media viewer.
///
/// Hidden chrome is removed from the hierarchy, so VoiceOver and hit testing see nothing while
/// the picture is immersive. The root does not take touches. Only the glass controls do, and a
/// tap on the picture reaches the page underneath.
///
/// `ZoneMap` is the only place a slot becomes a screen position.
struct MediaChrome: View {
    struct Header {
        let title: String
        let position: ItemPosition?
    }

    let isVisible: Bool
    let header: Header
    let controls: [ChromeControl]
    /// Present for video and audio. Nil for images, which keep the top bar only.
    let transport: PlaybackTransport?
    var isLandscape = false
    var onInteraction: () -> Void = {}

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
            .overlay(alignment: .leading) {
                if isVisible, let open = manifest.panels[.leading] {
                    LevelPanelView(title: open.title, panel: open.panel)
                        .padding(.leading, 18)
                        .transition(motion.slide(.leading))
                }
            }
            .overlay(alignment: .trailing) {
                if isVisible, let open = manifest.panels[.trailing] {
                    LevelPanelView(title: open.title, panel: open.panel)
                        .padding(.trailing, 18)
                        .transition(motion.slide(.trailing))
                }
            }
            .animation(motion.chrome, value: isVisible)
            .animation(motion.panel, value: manifest.openEdges)
            .environment(\.colorScheme, .dark)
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

/// Where each slot is drawn. Stage 3 matches the viewer as it works today.
private enum ZoneMap {
    static let topLeading = ChromeSlot.item
    static let topTrailing = ChromeSlot.dismiss
    /// Done is a word, so the trailing slot draws a text capsule instead of an icon.
    static let topTrailingShowsTitle = true
    /// Adjustments, then output, along the bottom above the timeline.
    static let bottomOrder: [ChromeSlot] = [.adjustments, .output]
}

/// Show, hide, and panel motion. Reduce Motion is already applied.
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
    let onInteraction: () -> Void
    let namespace: Namespace.ID

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            slot(ZoneMap.topLeading, showsTitle: false)
                .frame(maxWidth: .infinity, alignment: .leading)
            HeaderView(header: header)
                .layoutPriority(1)
            slot(ZoneMap.topTrailing, showsTitle: ZoneMap.topTrailingShowsTitle)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .safeAreaPadding(.top)
    }

    @ViewBuilder
    private func slot(_ slot: ChromeSlot, showsTitle: Bool) -> some View {
        let group = manifest.controls(in: slot)
        if showsTitle, let control = group.first, group.count == 1 {
            TitleCapsule(control: control, onInteraction: onInteraction)
                .vaultGlassID(slot, in: namespace)
        } else if !group.isEmpty {
            SlotGroup(
                slot: slot,
                controls: group,
                capacity: group.count,
                onInteraction: onInteraction,
                namespace: namespace
            )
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

private struct TitleCapsule: View {
    let control: ChromeControl
    let onInteraction: () -> Void

    var body: some View {
        Button(control.title) {
            onInteraction()
            if case .action(let perform) = control.kind {
                perform()
            }
        }
        .font(.body.weight(.semibold))
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .vaultGlass(Capsule(), interactive: true)
        .disabled(!control.isEnabled)
        .accessibilityIdentifier(control.id.rawValue)
        .accessibilityShowsLargeContentViewer()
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
        .padding(.bottom, 8)
        .frame(maxWidth: isLandscape ? 680 : .infinity)
        .safeAreaPadding(.horizontal)
        .safeAreaPadding(.bottom)
    }
}

/// Bottom slots in `ZoneMap.bottomOrder`. Width decides when a slot without a route picker folds.
/// The route picker is never measured with `ViewThatFits`, which would build a second
/// `AVRoutePickerView` for every candidate.
private struct AccessoryRow: View {
    let manifest: ChromeManifest
    let onInteraction: () -> Void
    let namespace: Namespace.ID

    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44
    @State private var availableWidth: CGFloat?

    private var diameter: CGFloat { min(max(side, 44), 44 * 1.4) }

    var body: some View {
        let groups = ZoneMap.bottomOrder.map { ($0, manifest.controls(in: $0)) }.filter { !$0.1.isEmpty }
        if !groups.isEmpty {
            HStack(spacing: 16) {
                ForEach(groups, id: \.0) { slot, controls in
                    SlotGroup(
                        slot: slot,
                        controls: controls,
                        capacity: capacity(for: slot, controls: controls, among: groups),
                        onInteraction: onInteraction,
                        namespace: namespace
                    )
                }
                Spacer(minLength: 0)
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44

    private var diameter: CGFloat { min(max(side, 44), 44 * 1.4) }

    var body: some View {
        let split = foldChromeControls(controls, capacity: capacity)
        VaultGlassGroup(spacing: 8) {
            SlotFace(
                slot: slot,
                inline: split.inline,
                folded: split.folded,
                diameter: diameter,
                onInteraction: onInteraction
            )
            .vaultGlassID(slot, in: namespace)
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
                glyphButton(systemImage: control.systemImage, prominence: .regular, ring: false) {
                    onInteraction()
                    perform()
                }
            case .toggle(let state):
                glyphButton(
                    systemImage: control.systemImage,
                    prominence: .regular,
                    ring: state.isOn,
                    tint: state.isOn ? theme.vaultAccent : .white
                ) {
                    onInteraction()
                    state.action()
                }
                .accessibilityValue(state.accessibilityValue)
                .accessibilityAddTraits(state.isOn ? .isSelected : [])
            case .menu(let sections):
                Menu {
                    ChromeMenuContent(sections: sections, onInteraction: onInteraction)
                } label: {
                    Image(systemName: control.systemImage)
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
        ring: Bool,
        tint: Color = .white,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
                .background {
                    if ring {
                        Circle()
                            .strokeBorder(.white.opacity(0.9), lineWidth: 1.5)
                            .padding(4)
                            .accessibilityHidden(true)
                    }
                }
        }
        .buttonStyle(VaultGlassButtonStyle(role: role, prominence: prominence))
        .accessibilityLabel(control.title)
        .accessibilityInputLabels([control.title])
    }
}

/// Skips the identifier when the control's own UIKit view already owns it.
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
            ForEach(controls) { control in
                foldedControl(control)
            }
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: diameter, height: diameter)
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
#Preview("Today's chrome") {
    MediaChrome(
        isVisible: true,
        header: MediaChrome.Header(title: "Hijack", position: ItemPosition(index: 2, count: 12)),
        controls: [
            .action(id: .close, slot: .dismiss, title: "Done", systemImage: "xmark") {},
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
            .airPlay()
        ],
        transport: nil
    )
    .background(Color(white: 0.2))
}
#endif
