import SwiftUI

/// Shared strength readout for every screen that sets a vault code.
///
/// The bar is decorative; the label and guidance carry the meaning, so the
/// control still reads correctly without colour perception and to VoiceOver.
struct VaultCodeStrengthMeter: View {
    let code: String

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let strength = VaultCodeStrength.evaluate(code)

        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.vaultCard)
                    Capsule()
                        .fill(strength.tint)
                        .frame(width: geo.size.width * strength.fraction)
                        .animation(
                            reduceMotion ? nil : CalcTheme.spring,
                            value: strength.fraction
                        )
                }
            }
            .frame(height: 6)

            Text(strength.label)
                .font(.callout)
                .foregroundStyle(theme.vaultSecondary)

            if let guidance = strength.guidance {
                Text(guidance)
                    .font(.footnote)
                    .foregroundStyle(theme.vaultSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Code strength")
        .accessibilityValue(
            [strength.label, strength.guidance]
                .compactMap { $0 }
                .joined(separator: ". ")
        )
    }
}
