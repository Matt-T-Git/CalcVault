import SwiftUI

struct RootView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSplash = true
    @State private var panicController = PanicModeController()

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
                VaultHomeView(store: session.activeStore, paths: session.activePaths)
                    .transition(.opacity)
                    .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
            }
        }
        .animation(reduceMotion ? nil : CalcTheme.softSpring, value: session.route)
        .overlay {
            // The vault survives transient interruptions now, so hide its contents from
            // app-switcher snapshots instead of relying on an immediate lock.
            if session.isObscured, session.route == .vault {
                theme.vaultBackground
                    .ignoresSafeArea()
                    .overlay {
                        Image(systemName: "lock.fill")
                            .font(.system(.largeTitle, design: .rounded).weight(.light))
                            .foregroundStyle(theme.vaultSecondary)
                            .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(localized: "Vault temporarily hidden"))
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
        .fullScreenCover(isPresented: calculatorCoachPresentation) {
            CalculatorCoachView {
                session.completeCalculatorCoach()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            session.handleScenePhase(newPhase)
        }
        .task {
            SnapshotShield.shared.start()
            SnapshotShield.shared.setArmed(session.route == .vault)
            panicController.onTrigger = {
                session.activatePanicMode()
            }
            updatePanicMonitor()
        }
        .onChange(of: session.route) { _, newRoute in
            SnapshotShield.shared.setArmed(newRoute == .vault)
            updatePanicMonitor()
            switch newRoute {
            case .calculator:
                CalcAccessibility.announce(String(localized: "Calculator"))
                if !showSplash {
                    session.presentCalculatorCoachIfNeeded()
                }
            case .setup:
                CalcAccessibility.announce(String(localized: "Vault setup"))
            case .vault:
                CalcAccessibility.announce(String(localized: "Vault"))
            }
        }
        .onChange(of: session.isUnlocked) { _, _ in
            updatePanicMonitor()
        }
        .onChange(of: session.panicModeEnabled) { _, _ in
            updatePanicMonitor()
        }
        .onChange(of: session.panicTriggers) { _, _ in
            updatePanicMonitor()
        }
        .overlay(alignment: .topLeading) {
            if session.route == .vault, session.isUnlocked, session.panicModeEnabled {
                ShakeCaptureView(onShake: panicController.handleShake)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .accessibilityHidden(true)
            }
        }
    }

    private func dismissSplash() {
        guard showSplash else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) {
            showSplash = false
        }
        session.presentCalculatorCoachIfNeeded()
    }

    private var calculatorCoachPresentation: Binding<Bool> {
        Binding(
            get: { session.isShowingCalculatorCoach },
            set: { presented in
                if presented {
                    session.isShowingCalculatorCoach = true
                } else {
                    session.completeCalculatorCoach()
                }
            }
        )
    }

    private func updatePanicMonitor() {
        let armed = session.route == .vault && session.isUnlocked && session.panicModeEnabled
        panicController.update(enabled: armed, triggers: session.panicTriggers)
    }
}
