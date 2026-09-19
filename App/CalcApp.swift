import SwiftUI

@main
struct CalcApp: App {
    @UIApplicationDelegateAdaptor(CalcAppDelegate.self) private var appDelegate
    @State private var session = AppSession()
    @State private var appearancePreferences = AppearancePreferences()
    @State private var vaultTipGuide = VaultTipGuide()

    init() {
        CurrentDevice.record()
        VaultTipCoordinator.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(appearancePreferences)
                .environment(vaultTipGuide)
                .modifier(PreferredAppearanceModifier(preferences: appearancePreferences))
        }
    }
}
