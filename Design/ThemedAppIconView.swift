import SwiftUI

/// Compact drawing of the Calc Home Screen icon for Settings previews.
struct ThemedAppIconView: View {
    var accent: AppAccent

    private let bodyFill = Color(red: 0.09, green: 0.10, blue: 0.12)
    private let displayFill = Color(red: 0.04, green: 0.045, blue: 0.055)
    private let keyFill = Color(red: 0.24, green: 0.26, blue: 0.30)

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let bodyRect = CGRect(x: side * 0.145, y: side * 0.125, width: side * 0.71, height: side * 0.75)
            let glyph = accent.usesDarkGlyphOnIcon ? bodyFill : Color.white

            ZStack {
                accent.swatch

                RoundedRectangle(cornerRadius: bodyRect.width * 0.18, style: .continuous)
                    .fill(bodyFill)
                    .frame(width: bodyRect.width, height: bodyRect.height)

                VStack(spacing: bodyRect.height * 0.07) {
                    RoundedRectangle(cornerRadius: bodyRect.width * 0.06, style: .continuous)
                        .fill(displayFill)
                        .frame(width: bodyRect.width * 0.78, height: bodyRect.height * 0.14)

                    HStack(spacing: bodyRect.width * 0.06) {
                        key(color: keyFill, glyph: .white)
                        key(color: keyFill, glyph: .white)
                    }
                    .frame(height: bodyRect.height * 0.26)

                    HStack(spacing: bodyRect.width * 0.06) {
                        key(color: keyFill, glyph: .white)
                        key(color: accent.swatch, glyph: glyph)
                    }
                    .frame(height: bodyRect.height * 0.26)
                }
                .frame(width: bodyRect.width * 0.78, height: bodyRect.height * 0.78)
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }

    private func key(color: Color, glyph: Color) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(color)
            .overlay {
                Capsule()
                    .fill(glyph)
                    .frame(width: 8, height: 1.5)
            }
    }
}
