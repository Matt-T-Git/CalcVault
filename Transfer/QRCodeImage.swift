import SwiftUI
import CoreImage.CIFilterBuiltins

/// Renders the pairing payload as a scannable code.
///
/// The payload is a live pre-shared key, so the image is only ever shown on
/// screen — never written to disk, shared, or copied.
struct QRCodeImage: View {
    let payload: Data
    var size: CGFloat = 220

    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            // Decorative glow, echoing Apple's migration animation. Purely
            // presentational; the code itself is static.
            Circle()
                .fill(theme.vaultAccent.opacity(0.18))
                .frame(width: size * 1.35, height: size * 1.35)
                .scaleEffect(isPulsing ? 1.06 : 0.97)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: 2.4).repeatForever(autoreverses: true),
                    value: isPulsing
                )
                .accessibilityHidden(true)

            if let image = makeImage() {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(.white)
                    )
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(theme.vaultCard)
                    .frame(width: size, height: size)
                    .overlay(Text("Couldn’t create the code"))
            }
        }
        .onAppear { isPulsing = true }
        // The image is meaningless to VoiceOver; the surrounding copy
        // explains what to do instead.
        .accessibilityHidden(true)
    }

    private func makeImage() -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = payload
        // Medium correction: the payload is small, and denser modules scan
        // more slowly at arm's length.
        filter.correctionLevel = "M"

        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
