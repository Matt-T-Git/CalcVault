import SwiftUI

struct RootView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase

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
                    .protectFromScreenCapture()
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
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(CalcTheme.vaultSecondary)
                    }
                    .transition(.opacity)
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
}
