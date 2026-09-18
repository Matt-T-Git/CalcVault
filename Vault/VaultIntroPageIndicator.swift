import SwiftUI

struct VaultIntroPageIndicator: View {
    @Binding var page: VaultIntroPage
    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            ForEach(VaultIntroPage.allCases) { item in
                Button {
                    select(item)
                } label: {
                    Capsule()
                        .fill(item == page ? theme.vaultAccent : theme.vaultSecondary.opacity(0.35))
                        .frame(width: item == page ? 22 : 8, height: 8)
                }
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(item == page ? [.isSelected] : [])
                .accessibilityIdentifier("vault.intro.page.\(item.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tour pages")
    }

    private func select(_ item: VaultIntroPage) {
        guard item != page else { return }
        if reduceMotion {
            page = item
        } else {
            withAnimation(CalcTheme.tourSoftSpring) {
                page = item
            }
        }
    }
}
