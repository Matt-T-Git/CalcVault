import Foundation
import Observation
import TipKit
import UIKit

enum VaultHomeTipStep: Int, CaseIterable, Equatable {
    case add
    case tabs
    case favourites
    case select
    case slideshow
    case settings
    case lock
    case done

    func shouldSkip(
        hasLibraryItems: Bool,
        hasSlideshowItems: Bool,
        skipSettings: Bool
    ) -> Bool {
        switch self {
        case .select:
            return !hasLibraryItems
        case .slideshow:
            return !hasSlideshowItems
        case .settings:
            return skipSettings
        case .add, .tabs, .favourites, .lock, .done:
            return false
        }
    }

    func next(
        hasLibraryItems: Bool,
        hasSlideshowItems: Bool,
        skipSettings: Bool
    ) -> VaultHomeTipStep {
        var step = self
        while true {
            guard let upcoming = VaultHomeTipStep(rawValue: step.rawValue + 1) else {
                return .done
            }
            step = upcoming
            if step.shouldSkip(
                hasLibraryItems: hasLibraryItems,
                hasSlideshowItems: hasSlideshowItems,
                skipSettings: skipSettings
            ) {
                continue
            }
            return step
        }
    }
}

enum VaultSettingsTipStep: Int, CaseIterable, Equatable {
    case security
    case look
    case decoy
    case panic
    case slideshows
    case clipboard
    case help
    case done

    func shouldSkip(includeDecoy: Bool) -> Bool {
        self == .decoy && !includeDecoy
    }

    func next(includeDecoy: Bool) -> VaultSettingsTipStep {
        var step = self
        while true {
            guard let upcoming = VaultSettingsTipStep(rawValue: step.rawValue + 1) else {
                return .done
            }
            step = upcoming
            if step.shouldSkip(includeDecoy: includeDecoy) {
                continue
            }
            return step
        }
    }
}

@MainActor
@Observable
final class VaultTipGuide {
    private(set) var homeStep: VaultHomeTipStep = .add
    private(set) var settingsStep: VaultSettingsTipStep = .security
    private(set) var hidesHomeTips = false

    var hasLibraryItems = false
    var hasSlideshowItems = false

    private var hasOpenedSettings = false
    private var includeDecoy = true

    static var autoAdvanceDuration: Duration {
        UIAccessibility.isVoiceOverRunning ? .seconds(8) : .seconds(2.2)
    }

    func updateAvailability(
        hasLibraryItems: Bool,
        hasSlideshowItems: Bool,
        includeDecoy: Bool
    ) {
        self.hasLibraryItems = hasLibraryItems
        self.hasSlideshowItems = hasSlideshowItems
        self.includeDecoy = includeDecoy
        resolveHomeStep()
        resolveSettingsStep()
    }

    func completeHomeStep(_ step: VaultHomeTipStep) {
        guard homeStep == step else { return }
        invalidateHome(step)
        homeStep = step.next(
            hasLibraryItems: hasLibraryItems,
            hasSlideshowItems: hasSlideshowItems,
            skipSettings: hasOpenedSettings
        )
    }

    func completeSettingsStep(_ step: VaultSettingsTipStep) {
        guard settingsStep == step else { return }
        invalidateSettings(step)
        settingsStep = step.next(includeDecoy: includeDecoy)
    }

    func noteSettingsOpened(includeDecoy: Bool) {
        self.includeDecoy = includeDecoy
        hidesHomeTips = true
        hasOpenedSettings = true
        if homeStep == .settings {
            completeHomeStep(.settings)
        } else {
            VaultTipCoordinator.settingsTip.invalidate(reason: .actionPerformed)
            resolveHomeStep()
        }
        resolveSettingsStep()
    }

    func noteSettingsClosed() {
        hidesHomeTips = false
        resolveHomeStep()
    }

    func resolveDisplayedTips() {
        resolveHomeStep(skipAlreadyDisplayed: true)
        resolveSettingsStep(skipAlreadyDisplayed: true)
    }

    func showsHomeTip(_ step: VaultHomeTipStep) -> Bool {
        !hidesHomeTips && homeStep == step
    }

    func showsSettingsTip(_ step: VaultSettingsTipStep) -> Bool {
        hidesHomeTips && settingsStep == step
    }

    private func resolveHomeStep(skipAlreadyDisplayed: Bool = false) {
        while homeStep != .done {
            let skipped = homeStep.shouldSkip(
                hasLibraryItems: hasLibraryItems,
                hasSlideshowItems: hasSlideshowItems,
                skipSettings: hasOpenedSettings
            )
            if skipped || (skipAlreadyDisplayed && hasAlreadyDisplayed(homeStep)) {
                homeStep = VaultHomeTipStep(rawValue: homeStep.rawValue + 1) ?? .done
                continue
            }
            break
        }
    }

    private func resolveSettingsStep(skipAlreadyDisplayed: Bool = false) {
        while settingsStep != .done {
            let skipped = settingsStep.shouldSkip(includeDecoy: includeDecoy)
            if skipped || (skipAlreadyDisplayed && hasAlreadyDisplayed(settingsStep)) {
                settingsStep = VaultSettingsTipStep(rawValue: settingsStep.rawValue + 1) ?? .done
                continue
            }
            break
        }
    }

    private func hasAlreadyDisplayed(_ step: VaultHomeTipStep) -> Bool {
        !tip(for: step).shouldDisplay
    }

    private func hasAlreadyDisplayed(_ step: VaultSettingsTipStep) -> Bool {
        !tip(for: step).shouldDisplay
    }

    private func tip(for step: VaultHomeTipStep) -> any Tip {
        switch step {
        case .add: VaultTipCoordinator.importTip
        case .tabs: VaultTipCoordinator.tabsTip
        case .favourites: VaultTipCoordinator.favouritesTip
        case .select: VaultTipCoordinator.selectTip
        case .slideshow: VaultTipCoordinator.slideshowTip
        case .settings: VaultTipCoordinator.settingsTip
        case .lock: VaultTipCoordinator.lockTip
        case .done: VaultTipCoordinator.lockTip
        }
    }

    private func tip(for step: VaultSettingsTipStep) -> any Tip {
        switch step {
        case .security: VaultTipCoordinator.settingsSecurityTip
        case .look: VaultTipCoordinator.settingsLookTip
        case .decoy: VaultTipCoordinator.settingsDecoyTip
        case .panic: VaultTipCoordinator.settingsPanicTip
        case .slideshows: VaultTipCoordinator.settingsSlideshowsTip
        case .clipboard: VaultTipCoordinator.settingsClipboardTip
        case .help: VaultTipCoordinator.settingsHelpTip
        case .done: VaultTipCoordinator.settingsHelpTip
        }
    }

    private func invalidateHome(_ step: VaultHomeTipStep) {
        switch step {
        case .add: VaultTipCoordinator.importTip.invalidate(reason: .actionPerformed)
        case .tabs: VaultTipCoordinator.tabsTip.invalidate(reason: .actionPerformed)
        case .favourites: VaultTipCoordinator.favouritesTip.invalidate(reason: .actionPerformed)
        case .select: VaultTipCoordinator.selectTip.invalidate(reason: .actionPerformed)
        case .slideshow: VaultTipCoordinator.slideshowTip.invalidate(reason: .actionPerformed)
        case .settings: VaultTipCoordinator.settingsTip.invalidate(reason: .actionPerformed)
        case .lock: VaultTipCoordinator.lockTip.invalidate(reason: .actionPerformed)
        case .done: break
        }
    }

    private func invalidateSettings(_ step: VaultSettingsTipStep) {
        switch step {
        case .security: VaultTipCoordinator.settingsSecurityTip.invalidate(reason: .actionPerformed)
        case .look: VaultTipCoordinator.settingsLookTip.invalidate(reason: .actionPerformed)
        case .decoy: VaultTipCoordinator.settingsDecoyTip.invalidate(reason: .actionPerformed)
        case .panic: VaultTipCoordinator.settingsPanicTip.invalidate(reason: .actionPerformed)
        case .slideshows: VaultTipCoordinator.settingsSlideshowsTip.invalidate(reason: .actionPerformed)
        case .clipboard: VaultTipCoordinator.settingsClipboardTip.invalidate(reason: .actionPerformed)
        case .help: VaultTipCoordinator.settingsHelpTip.invalidate(reason: .actionPerformed)
        case .done: break
        }
    }
}
