import SwiftUI

struct RootView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSplash = true

    var body: some View {
        Group {
            switch session.route {
            case .calculator:
                CalculatorView()
                    .transition(.opacity)
            case .setup:
                SetupView()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            case .vault:
                VaultHomeView()
                    .transition(.opacity)
                    .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
            }
        }
        .animation(CalcTheme.softSpring, value: session.route)
        .overlay {
            // The vault survives transient interruptions now, so hide its contents from
            // app-switcher snapshots instead of relying on an immediate lock.
            if session.isObscured, session.route == .vault {
                CalcTheme.vaultBackground
                    .ignoresSafeArea()
                    .overlay {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 68, weight: .light))
                            .foregroundStyle(CalcTheme.vaultSecondary)
                    }
                    .transition(.opacity)
            }
        }
        .overlay {
            if showSplash {
                SplashView(onFinished: dismissSplash)
                    .transition(.opacity)
                    .onTapGesture(perform: dismissSplash)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            session.handleScenePhase(newPhase)
        }
        .task {
            SnapshotShield.shared.start()
            SnapshotShield.shared.setArmed(session.route == .vault)
        }
        .onChange(of: session.route) { _, newRoute in
            SnapshotShield.shared.setArmed(newRoute == .vault)
        }
    }

    private func dismissSplash() {
        guard showSplash else { return }
        withAnimation(.easeOut(duration: 0.4)) {
            showSplash = false
        }
    }
}
