import SwiftUI

@main
struct CalcApp: App {
    @UIApplicationDelegateAdaptor(CalcAppDelegate.self) private var appDelegate
    @State private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .preferredColorScheme(.dark)
        }
    }
}
