import SwiftUI

@main
struct CalcApp: App {
    @UIApplicationDelegateAdaptor(CalcAppDelegate.self) private var appDelegate
    @State private var session = AppSession()
    @State private var appearancePreferences = AppearancePreferences()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(appearancePreferences)
                .modifier(PreferredAppearanceModifier(preferences: appearancePreferences))
        }
    }
}
