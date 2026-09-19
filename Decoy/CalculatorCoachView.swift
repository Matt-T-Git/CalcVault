import SwiftUI

enum CalculatorCoachPage: Int, CaseIterable, Identifiable {
    case store
    case open

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .store: String(localized: "Store Memory")
        case .open: String(localized: "Open Memory")
        }
    }

    var message: String {
        switch self {
        case .store:
            String(localized: "Hold AC, then choose a code of at least 8 characters.")
        case .open:
            String(localized: "Hold AC and enter your code.\n\nAfter Face ID is on, hold the calculator display.\n\nVoiceOver uses the Open Memory action on AC.")
        }
    }
}

struct CalculatorCoachView: View {
    var mode: CalculatorCoachMode = .onboarding
    var onFinished: () -> Void

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = CalculatorCoachPage.store
    @AccessibilityFocusState private var focusedPage: CalculatorCoachPage?

    private var isLastPage: Bool { page == CalculatorCoachPage.allCases.last }

    var body: some View {
        VStack(spacing: 0) {
            if mode.showsSkip {
                HStack {
                    Spacer()
                    Button("Skip", action: finish)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.operatorKey)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier(CalcAccessibilityID.calculatorCoachSkip)
                        .accessibilityHint("Closes the Memory guide and shows the calculator.")
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }

            TabView(selection: $page) {
                ForEach(CalculatorCoachPage.allCases) { item in
                    CalculatorCoachPageContent(
                        page: item,
                        isActive: item == page,
                        focusedPage: $focusedPage
                    )
                    .tag(item)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(reduceMotion ? nil : CalcTheme.tourSoftSpring, value: page)

            HStack(spacing: 8) {
                ForEach(CalculatorCoachPage.allCases) { item in
                    Button {
                        select(item)
                    } label: {
                        Capsule()
                            .fill(item == page ? theme.operatorKey : theme.secondaryText.opacity(0.35))
                            .frame(width: item == page ? 22 : 8, height: 8)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(item == page ? [.isSelected] : [])
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Memory guide pages")

            Button(action: advanceOrFinish) {
                Text(isLastPage ? mode.finishTitle : String(localized: "Continue"))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Capsule().fill(theme.operatorKey))
                    .foregroundStyle(theme.accentForeground)
                    .contentTransition(reduceMotion ? .identity : .opacity)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .accessibilityIdentifier(
                isLastPage
                    ? CalcAccessibilityID.calculatorCoachGetStarted
                    : CalcAccessibilityID.calculatorCoachContinue
            )
            .accessibilityHint(
                Text(
                    isLastPage
                        ? mode.finishHint
                        : String(localized: "Shows the next guide page.")
                )
            )
        }
        .background(theme.keypadBackground.ignoresSafeArea())
        .accessibilityIdentifier(CalcAccessibilityID.calculatorCoach)
        .interactiveDismissDisabled()
        .onAppear { focusedPage = page }
        .onChange(of: page) { _, newPage in
            focusedPage = newPage
            Haptics.keyTap()
            CalcAccessibility.announce("\(newPage.title). \(newPage.message)")
        }
    }

    private func select(_ item: CalculatorCoachPage) {
        guard item != page else { return }
        if reduceMotion {
            page = item
        } else {
            withAnimation(CalcTheme.tourSoftSpring) {
                page = item
            }
        }
    }

    private func advanceOrFinish() {
        if isLastPage {
            finish()
            return
        }
        guard let next = CalculatorCoachPage(rawValue: page.rawValue + 1) else {
            finish()
            return
        }
        select(next)
    }

    private func finish() {
        onFinished()
    }
}

private struct CalculatorCoachPageContent: View {
    let page: CalculatorCoachPage
    let isActive: Bool
    var focusedPage: AccessibilityFocusState<CalculatorCoachPage?>.Binding

    @Environment(\.calcTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Group {
                    switch page {
                    case .store:
                        CalculatorCoachHoldKeyScene(isActive: isActive)
                    case .open:
                        CalculatorCoachHoldDisplayScene(isActive: isActive)
                    }
                }
                .padding(.top, 12)

                Text(page.title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(theme.displayText)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityValue(pageLabel)
                    .accessibilityFocused(focusedPage, equals: page)

                Text(page.message)
                    .font(.body)
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity)
        }
    }

    private var pageLabel: String {
        String(localized: "Page \(page.rawValue + 1) of \(CalculatorCoachPage.allCases.count)")
    }
}
