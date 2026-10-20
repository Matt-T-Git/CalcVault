import SwiftUI

struct PlaybackControlID: RawRepresentable, Hashable, Sendable {
    let rawValue: String

    static let close = PlaybackControlID(rawValue: "media.close")
    static let options = PlaybackControlID(rawValue: "media.options")
    static let pictureInPicture = PlaybackControlID(rawValue: "media.pictureInPicture")
    static let airPlay = PlaybackControlID(rawValue: "media.airPlay")
    static let brightness = PlaybackControlID(rawValue: "media.brightness")
    static let volume = PlaybackControlID(rawValue: "media.volume")
    static let fitFill = PlaybackControlID(rawValue: "media.fitFill")
    static let playPause = PlaybackControlID(rawValue: "media.playPause")
    static let skipBack = PlaybackControlID(rawValue: "media.skipBack")
    static let skipForward = PlaybackControlID(rawValue: "media.skipForward")
    static let playbackPosition = PlaybackControlID(rawValue: "media.playbackPosition")

    static func more(_ slot: ChromeSlot) -> PlaybackControlID {
        PlaybackControlID(rawValue: "media.more.\(slot)")
    }
}

enum ChromeSlot: Hashable {
    case dismiss
    case output
    case item
    case adjustments
}

struct ChromeControl: Identifiable {
    let id: PlaybackControlID
    let slot: ChromeSlot
    let title: String
    let systemImage: String
    let isEnabled: Bool
    let kind: Kind

    enum Kind {
        case action(() -> Void)
        case toggle(ToggleState)
        case menu([ChromeMenuSection])
        /// The system AirPlay route picker. A real `AVRoutePickerView` that is never restyled
        /// and never folded into a menu.
        case routePicker
    }

    struct ToggleState {
        let isOn: Bool
        let accessibilityValue: String
        let reveals: LevelPanel?
        let action: () -> Void
    }

    /// Route pickers are UIKit views and cannot become menu items. Everything else can.
    var canFold: Bool {
        if case .routePicker = kind { return false }
        return true
    }

    static func action(
        id: PlaybackControlID,
        slot: ChromeSlot,
        title: String,
        systemImage: String,
        isEnabled: Bool = true,
        perform: @escaping () -> Void
    ) -> ChromeControl {
        ChromeControl(id: id, slot: slot, title: title, systemImage: systemImage, isEnabled: isEnabled, kind: .action(perform))
    }

    static func toggle(
        id: PlaybackControlID,
        slot: ChromeSlot,
        title: String,
        systemImage: String,
        isOn: Bool,
        isEnabled: Bool = true,
        accessibilityValue: String,
        reveals: LevelPanel? = nil,
        action: @escaping () -> Void
    ) -> ChromeControl {
        let state = ToggleState(isOn: isOn, accessibilityValue: accessibilityValue, reveals: reveals, action: action)
        return ChromeControl(id: id, slot: slot, title: title, systemImage: systemImage, isEnabled: isEnabled, kind: .toggle(state))
    }

    static func menu(
        id: PlaybackControlID,
        slot: ChromeSlot,
        title: String,
        systemImage: String,
        sections: [ChromeMenuSection]
    ) -> ChromeControl {
        ChromeControl(id: id, slot: slot, title: title, systemImage: systemImage, isEnabled: true, kind: .menu(sections))
    }

    static func airPlay(slot: ChromeSlot = .output) -> ChromeControl {
        ChromeControl(
            id: .airPlay,
            slot: slot,
            title: String(localized: "AirPlay"),
            systemImage: "airplayvideo",
            isEnabled: true,
            kind: .routePicker
        )
    }

    private init(
        id: PlaybackControlID,
        slot: ChromeSlot,
        title: String,
        systemImage: String,
        isEnabled: Bool,
        kind: Kind
    ) {
        self.id = id
        self.slot = slot
        self.title = title
        self.systemImage = systemImage
        self.isEnabled = isEnabled
        self.kind = kind
    }
}

struct ItemPosition: Equatable, Sendable {
    let index: Int
    let count: Int

    init?(index: Int, count: Int) {
        guard count > 1, (0..<count).contains(index) else { return nil }
        self.index = index
        self.count = count
    }

    var label: String {
        String(localized: "\(index + 1) of \(count)")
    }
}

struct LevelPanel {
    let edge: HorizontalEdge
    let value: Binding<Float>
    let icon: String
    var zeroIcon: String?
    var onCommit: () -> Void = {}
}

struct ChromeMenuSection {
    let entries: [ChromeMenuEntry]
}

struct ChromeMenuEntry: Identifiable {
    let title: String
    let systemImage: String
    let action: () -> Void

    var id: String { title }
}

/// The control list grouped by slot, with its open panels, checked once per render.
///
/// Duplicate ids keep the first control, and each edge shows the panel of the first open
/// toggle that targets it. Everything dropped is listed in `conflicts`, so debug builds can
/// assert while release builds stay deterministic.
struct ChromeManifest {
    struct OpenPanel {
        let title: String
        let panel: LevelPanel
    }

    private(set) var controlsBySlot: [ChromeSlot: [ChromeControl]] = [:]
    private(set) var panels: [HorizontalEdge: OpenPanel] = [:]
    private(set) var conflicts: [PlaybackControlID] = []

    init(_ controls: [ChromeControl]) {
        var seen: Set<PlaybackControlID> = []
        for control in controls {
            guard seen.insert(control.id).inserted else {
                conflicts.append(control.id)
                continue
            }
            controlsBySlot[control.slot, default: []].append(control)
            guard case .toggle(let state) = control.kind, state.isOn, let panel = state.reveals else { continue }
            if panels[panel.edge] == nil {
                panels[panel.edge] = OpenPanel(title: control.title, panel: panel)
            } else {
                conflicts.append(control.id)
            }
        }
    }

    func controls(in slot: ChromeSlot) -> [ChromeControl] {
        controlsBySlot[slot] ?? []
    }

    var openEdges: Set<HorizontalEdge> {
        Set(panels.keys)
    }
}

func foldChromeControls(
    _ controls: [ChromeControl],
    capacity: Int
) -> (inline: [ChromeControl], folded: [ChromeControl]) {
    guard controls.count > capacity else { return (controls, []) }
    var budget = max(capacity - 1, 0) - controls.count { !$0.canFold }
    var inline: [ChromeControl] = []
    var folded: [ChromeControl] = []
    for control in controls {
        if !control.canFold {
            inline.append(control)
        } else if budget > 0 {
            inline.append(control)
            budget -= 1
        } else {
            folded.append(control)
        }
    }
    guard folded.count > 1 else { return (controls, []) }
    return (inline, folded)
}
