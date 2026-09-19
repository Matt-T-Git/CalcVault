import SwiftUI

struct VaultIntroPageIndicator: View {
    @Binding var page: VaultIntroPage
    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let dotSize: CGFloat = 7
    private let selectedWidth: CGFloat = 18
    private let hitSize: CGFloat = 44
    /// Keeps 44pt targets while packing 9 dots inside the Continue button inset.
    private let centerDistance: CGFloat = 20

    var body: some View {
        HStack(spacing: centerDistance - hitSize) {
            ForEach(VaultIntroPage.allCases) { item in
                Button {
                    select(item)
                } label: {
                    Capsule()
                        .fill(item == page ? theme.vaultAccent : theme.vaultSecondary.opacity(0.35))
                        .frame(width: item == page ? selectedWidth : dotSize, height: dotSize)
                }
                .buttonStyle(.plain)
                .frame(width: hitSize, height: hitSize)
                .contentShape(Rectangle())
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(item == page ? [.isSelected] : [])
                .accessibilityIdentifier("vault.intro.page.\(item.rawValue)")
                .accessibilityShowsLargeContentViewer {
                    Label(item.title, systemImage: "circle.fill")
                }
            }
        }
        .padding(.horizontal, 24)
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
