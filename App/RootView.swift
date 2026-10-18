import SwiftUI

struct RootView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSplash = true
    @State private var panicController = PanicModeController()
    @State private var tiltController = TiltHideController()
    @State private var tiltCoverage = TiltHideCoverage.uncovered
    @State private var tiltVisualProgress: Double = 0
    @State private var tiltTargetProgress: Double = 0
    @State private var tiltAnimationID = 0
    @State private var tiltSweepEdge: TiltHideEdge = .leading
    @State private var tiltCoverSettled = false
    @State private var tiltStatusBarHidden = false
    @State private var tiltWasCovered = false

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
                    .overlay {
                        if session.tiltHideEnabled {
                            TiltHideCover(
                                style: session.tiltHideStyle,
                                progress: tiltVisualProgress,
                                edge: tiltSweepEdge,
                                isSettled: tiltCoverSettled,
                                onShow: showTiltScreen
                            )
                        }
                    }
            }
        }
        .animation(reduceMotion ? nil : CalcTheme.softSpring, value: session.route)
        .statusBarHidden(tiltStatusBarHidden)
        .persistentSystemOverlays(tiltStatusBarHidden ? .hidden : .automatic)
        .overlay {
            // The vault survives transient interruptions now, so hide its contents from
            // app-switcher snapshots instead of relying on an immediate lock.
            if session.isObscured, session.route == .vault {
                let _ = VaultPictureInPictureController.log.info("RootView lock overlay shown")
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
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            session.handleScenePhase(.active)
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultShouldUncover)) { _ in
            session.suppressLockForPictureInPictureReturn()
        }
        .task {
            SnapshotShield.shared.start()
            SnapshotShield.shared.setArmed(session.route == .vault)
            panicController.onTrigger = {
                session.activatePanicMode()
            }
            tiltController.onCoverage = { coverage in
                applyTiltCoverage(coverage)
            }
            updatePanicMonitor()
            updateTiltMonitor()
        }
        .onChange(of: session.route) { _, newRoute in
            SnapshotShield.shared.setArmed(newRoute == .vault)
            updatePanicMonitor()
            updateTiltMonitor()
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
            updateTiltMonitor()
        }
        .onChange(of: session.panicModeEnabled) { _, _ in
            updatePanicMonitor()
        }
        .onChange(of: session.panicTriggers) { _, _ in
            updatePanicMonitor()
        }
        .onChange(of: session.tiltHideEnabled) { _, _ in
            updateTiltMonitor()
        }
        .onChange(of: session.isObscured) { _, _ in
            updateTiltMonitor()
        }
        .onChange(of: session.tiltHideCommand) { _, _ in
            syncTiltPresentation(animated: true)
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

    private var displayedTiltCoverage: TiltHideCoverage {
        switch session.tiltHideCommand {
        case .hidden:
            TiltHideCoverage(progress: 1, edge: tiltCoverage.edge)
        case .shown:
            .uncovered
        case .follow:
            tiltCoverage
        }
    }

    private func updateTiltMonitor() {
        let armed = session.route == .vault
            && session.isUnlocked
            && session.tiltHideEnabled
            && !session.isObscured
        tiltController.update(enabled: armed)
        guard !armed else { return }
        tiltWasCovered = false
        tiltCoverage = .uncovered
        tiltTargetProgress = 0
        tiltVisualProgress = 0
        tiltStatusBarHidden = false
        tiltCoverSettled = false
        tiltAnimationID += 1
        if session.tiltHideCommand != .follow {
            session.tiltHideCommand = .follow
        }
    }

    private func applyTiltCoverage(_ coverage: TiltHideCoverage) {
        tiltCoverage = coverage
        if session.tiltHideCommand == .shown, coverage.progress == 0 {
            session.tiltHideCommand = .follow
        }
        syncTiltPresentation(animated: true)
    }

    private func showTiltScreen() {
        session.tiltHideCommand = .shown
    }

    private func syncTiltPresentation(animated: Bool) {
        let target = displayedTiltCoverage.progress
        guard target != tiltTargetProgress else { return }
        tiltTargetProgress = target
        tiltAnimationID += 1
        let animationID = tiltAnimationID
        tiltCoverSettled = false
        if target > 0 {
            tiltSweepEdge = displayedTiltCoverage.edge
            tiltStatusBarHidden = true
        }
        let animation: Animation? = animated && !reduceMotion ? .easeInOut(duration: 0.5) : nil
        if let animation {
            withAnimation(animation) {
                tiltVisualProgress = target
            } completion: {
                finishTiltPresentation(target: target, animationID: animationID)
            }
        } else {
            tiltVisualProgress = target
            finishTiltPresentation(target: target, animationID: animationID)
        }
    }

    private func finishTiltPresentation(target: Double, animationID: Int) {
        guard animationID == tiltAnimationID else { return }
        tiltCoverSettled = target >= 1
        if target == 0 {
            tiltStatusBarHidden = false
        }
        if target >= 1, !tiltWasCovered {
            tiltWasCovered = true
            CalcAccessibility.announce(String(localized: "Screen hidden"))
        } else if target == 0, tiltWasCovered {
            tiltWasCovered = false
            CalcAccessibility.announce(String(localized: "Screen shown"))
        }
    }
}
