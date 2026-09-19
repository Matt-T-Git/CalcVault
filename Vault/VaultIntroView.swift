import SwiftUI

struct VaultIntroView: View {
    var mode: VaultIntroMode = .onboarding
    var onFinished: () -> Void

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = VaultIntroPage.vault
    @AccessibilityFocusState private var focusedPage: VaultIntroPage?

    private var isLastPage: Bool { page == VaultIntroPage.allCases.last }

    var body: some View {
        VStack(spacing: 0) {
            if mode.showsSkip {
                HStack {
                    Spacer()
                    Button("Skip", action: finish)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.vaultAccent)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier(CalcAccessibilityID.vaultIntroSkip)
                        .accessibilityHint("Closes the tour and opens Vault.")
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }

            TabView(selection: $page) {
                ForEach(VaultIntroPage.allCases) { item in
                    VaultIntroPageContent(
                        page: item,
                        isActive: item == page,
                        focusedPage: $focusedPage
                    )
                    .tag(item)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(reduceMotion ? nil : CalcTheme.tourSoftSpring, value: page)

            VaultIntroPageIndicator(page: $page)
                .padding(.top, 4)

            Button(action: advanceOrFinish) {
                Text(isLastPage ? mode.finishTitle : String(localized: "Continue"))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Capsule().fill(theme.vaultAccent))
                    .foregroundStyle(theme.accentForeground)
                    .contentTransition(reduceMotion ? .identity : .opacity)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .animation(reduceMotion ? nil : CalcTheme.tourSoftSpring, value: isLastPage)
            .accessibilityIdentifier(
                isLastPage
                    ? CalcAccessibilityID.vaultIntroGetStarted
                    : CalcAccessibilityID.vaultIntroContinue
            )
            .accessibilityHint(
                Text(
                    isLastPage
                        ? mode.finishHint
                        : String(localized: "Shows the next tour page.")
                )
            )
        }
        .background(theme.vaultBackground.ignoresSafeArea())
        .accessibilityIdentifier(CalcAccessibilityID.vaultIntro)
        .interactiveDismissDisabled()
        .onAppear {
            focusedPage = page
        }
        .onChange(of: page) { _, newPage in
            focusedPage = newPage
            Haptics.keyTap()
            CalcAccessibility.announce("\(newPage.title). \(newPage.message)")
        }
    }

    private func advanceOrFinish() {
        if isLastPage {
            finish()
            return
        }
        let nextIndex = page.rawValue + 1
        guard let next = VaultIntroPage(rawValue: nextIndex) else {
            finish()
            return
        }
        if reduceMotion {
            page = next
        } else {
            withAnimation(CalcTheme.tourSoftSpring) {
                page = next
            }
        }
    }

    private func finish() {
        onFinished()
    }
}

private struct VaultIntroPageContent: View {
    let page: VaultIntroPage
    let isActive: Bool
    var focusedPage: AccessibilityFocusState<VaultIntroPage?>.Binding

    @Environment(\.calcTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                hero
                    .padding(.top, 8)

                Text(page.title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(theme.primaryText)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityValue(pageLabel)
                    .accessibilityFocused(focusedPage, equals: page)

                Text(page.attributedMessage)
                    .font(.body)
                    .foregroundStyle(theme.vaultSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var hero: some View {
        switch page {
        case .vault:
            VaultIntroVaultScene(isActive: isActive)
        case .add:
            VaultIntroAddScene(isActive: isActive)
        case .browse:
            VaultIntroBrowseScene(isActive: isActive)
        case .play:
            VaultIntroPlayScene(isActive: isActive)
        case .edit:
            VaultIntroEditScene(isActive: isActive)
        case .lock:
            VaultIntroLockScene(isActive: isActive)
        case .security:
            VaultIntroSecurityScene(isActive: isActive)
        case .appearance:
            VaultIntroAppearanceScene(isActive: isActive)
        case .backup:
            VaultIntroBackupScene(isActive: isActive)
        case .transfer:
            VaultIntroTransferScene(isActive: isActive)
        }
    }

    private var pageLabel: String {
        String(localized: "Page \(page.rawValue + 1) of \(VaultIntroPage.allCases.count)")
    }
}
