import CoreImage
import CoreImage.CIFilterBuiltins
import PencilKit
import UIKit

struct PhotoRenderPackage: @unchecked Sendable {
    var source: CGImage
    var quarterTurns: Int
    var flipHorizontal: Bool
    var flipVertical: Bool
    var straightenDegrees: Double
    var brightness: Double
    var contrast: Double
    var exposure: Double
    var redactions: [RedactionStroke]
    var ink: CGImage?
    var label: CGImage?
    var crop: CGRect
    var includeRedaction: Bool
    var includeCrop: Bool
    var maxPixel: CGFloat?
}

enum PhotoEditRenderer {
    @MainActor
    static func package(
        source: CGImage,
        session: PhotoEditSession,
        includeInk: Bool,
        includeLabel: Bool,
        includeRedaction: Bool,
        includeCrop: Bool,
        maxPixel: CGFloat?
    ) -> PhotoRenderPackage {
        let oriented = orientedImage(
            source: source,
            quarterTurns: session.quarterTurns,
            flipHorizontal: session.flipHorizontal,
            flipVertical: session.flipVertical,
            straightenDegrees: session.straighten,
            maxPixel: maxPixel
        )
        let extent = oriented.extent.size
        let ink = includeInk ? rasterizeInk(session.ink, size: extent) : nil
        let label = includeLabel ? rasterizeLabels(session.labels, size: extent) : nil
        return PhotoRenderPackage(
            source: source,
            quarterTurns: session.quarterTurns,
            flipHorizontal: session.flipHorizontal,
            flipVertical: session.flipVertical,
            straightenDegrees: session.straighten,
            brightness: session.brightness,
            contrast: session.contrast,
            exposure: session.exposure,
            redactions: session.redactions,
            ink: ink,
            label: label,
            crop: session.crop,
            includeRedaction: includeRedaction,
            includeCrop: includeCrop,
            maxPixel: maxPixel
        )
    }

    @concurrent
    static func render(_ package: PhotoRenderPackage) async -> CGImage? {
        if Task.isCancelled { return nil }
        var image = orientedImage(
            source: package.source,
            quarterTurns: package.quarterTurns,
            flipHorizontal: package.flipHorizontal,
            flipVertical: package.flipVertical,
            straightenDegrees: package.straightenDegrees,
            maxPixel: package.maxPixel
        )
        image = applyAdjustments(
            image,
            brightness: package.brightness,
            contrast: package.contrast,
            exposure: package.exposure
        )
        if let ink = package.ink {
            image = composite(ink, over: image)
        }
        if package.includeRedaction {
            image = applyRedactions(package.redactions, to: image)
        }
        if Task.isCancelled { return nil }
        if let label = package.label {
            image = composite(label, over: image)
        }
        if package.includeCrop {
            image = crop(image, normalized: package.crop)
        }
        let context = CIContext(options: [.cacheIntermediates: false])
        return context.createCGImage(image, from: image.extent)
    }

    @MainActor
    private static func rasterizeInk(_ drawing: PKDrawing, size: CGSize) -> CGImage? {
        guard size.width > 1, size.height > 1, !drawing.strokes.isEmpty else { return nil }
        let scaled = drawing.transformed(
            using: CGAffineTransform(scaleX: size.width, y: size.height)
        )
        return scaled.image(from: CGRect(origin: .zero, size: size), scale: 1).cgImage
    }

    @MainActor
    private static func rasterizeLabels(_ labels: [PhotoLabel], size: CGSize) -> CGImage? {
        let visible = labels.filter(\.isVisible)
        guard !visible.isEmpty, size.width > 1, size.height > 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { _ in
            for label in visible {
                let font = PhotoLabelMetrics.uiFont(text: label.text, in: size, scale: label.scale)
                let color = UIColor(red: label.red, green: label.green, blue: label.blue, alpha: label.alpha)
                let textSize = (label.text as NSString).size(withAttributes: [.font: font])
                let origin = CGPoint(
                    x: label.center.x * size.width - textSize.width / 2,
                    y: label.center.y * size.height - textSize.height / 2
                )
                (label.text as NSString).draw(
                    at: origin,
                    withAttributes: [
                        .font: font,
                        .foregroundColor: color
                    ]
                )
            }
        }
        return image.cgImage
    }

    private static func orientedImage(
        source: CGImage,
        quarterTurns: Int,
        flipHorizontal: Bool,
        flipVertical: Bool,
        straightenDegrees: Double,
        maxPixel: CGFloat?
    ) -> CIImage {
        var image = CIImage(cgImage: source)
        let turns = ((quarterTurns % 4) + 4) % 4
        if turns == 1 {
            image = image.oriented(.right)
        } else if turns == 2 {
            image = image.oriented(.down)
        } else if turns == 3 {
            image = image.oriented(.left)
        }
        image = resetOrigin(image)
        if flipHorizontal {
            image = resetOrigin(image.transformed(by: CGAffineTransform(scaleX: -1, y: 1)))
        }
        if flipVertical {
            image = resetOrigin(image.transformed(by: CGAffineTransform(scaleX: 1, y: -1)))
        }
        if abs(straightenDegrees) > 0.05 {
            let filter = CIFilter.straighten()
            filter.inputImage = image
            filter.angle = Float(straightenDegrees * .pi / 180)
            if let output = filter.outputImage {
                image = resetOrigin(output)
            }
        }
        return limit(image, maxPixel: maxPixel)
    }

    private static func applyAdjustments(
        _ image: CIImage,
        brightness: Double,
        contrast: Double,
        exposure: Double
    ) -> CIImage {
        var image = image
        if brightness != 0 || contrast != 1 {
            let filter = CIFilter.colorControls()
            filter.inputImage = image
            filter.brightness = Float(brightness)
            filter.contrast = Float(contrast)
            filter.saturation = 1
            if let output = filter.outputImage {
                image = output
            }
        }
        if exposure != 0 {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = image
            filter.ev = Float(exposure)
            if let output = filter.outputImage {
                image = output
            }
        }
        return image
    }

    private static func applyRedactions(_ strokes: [RedactionStroke], to image: CIImage) -> CIImage {
        var image = image
        for stroke in strokes where stroke.points.count >= 2 {
            let extent = image.extent
            guard let mask = strokeMask(stroke, extent: extent) else { continue }
            let filtered: CIImage
            let pixelWidth = max(stroke.width * extent.width, 1)
            if stroke.style == .blur {
                let sigma = min(max(pixelWidth * 0.45, 8), 80)
                filtered = image.clampedToExtent()
                    .applyingGaussianBlur(sigma: sigma)
                    .cropped(to: extent)
            } else {
                let filter = CIFilter.pixellate()
                filter.inputImage = image
                filter.center = CGPoint(x: extent.midX, y: extent.midY)
                filter.scale = Float(min(max(pixelWidth * 0.55, 12), 64))
                filtered = filter.outputImage?.cropped(to: extent) ?? image
            }
            let revealed = filtered.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: image,
                kCIInputMaskImageKey: mask
            ])
            image = revealed.cropped(to: extent)
        }
        return image
    }

    private static func strokeMask(_ stroke: RedactionStroke, extent: CGRect) -> CIImage? {
        let width = Int(extent.width.rounded(.up))
        let height = Int(extent.height.rounded(.up))
        guard width > 1, height > 1 else { return nil }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setStrokeColor(gray: 1, alpha: 1)
        context.setLineWidth(max(stroke.width * extent.width, 1))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        guard let first = stroke.points.first else { return nil }
        context.beginPath()
        context.move(to: pixel(first, extent: extent))
        for point in stroke.points.dropFirst() {
            context.addLine(to: pixel(point, extent: extent))
        }
        context.strokePath()
        guard let cg = context.makeImage() else { return nil }
        var mask = resetOrigin(CIImage(cgImage: cg))
        let scaleX = extent.width / max(mask.extent.width, 1)
        let scaleY = extent.height / max(mask.extent.height, 1)
        if abs(scaleX - 1) > 0.001 || abs(scaleY - 1) > 0.001 {
            mask = resetOrigin(mask.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY)))
        }
        return mask
    }

    /// Normalized top-left points into CIImage's bottom-left space.
    private static func pixel(_ point: CGPoint, extent: CGRect) -> CGPoint {
        CGPoint(
            x: extent.minX + point.x * extent.width,
            y: extent.minY + (1 - point.y) * extent.height
        )
    }

    private static func composite(_ overlay: CGImage, over image: CIImage) -> CIImage {
        var overlayImage = resetOrigin(CIImage(cgImage: overlay))
        let extent = image.extent
        let scaleX = extent.width / max(overlayImage.extent.width, 1)
        let scaleY = extent.height / max(overlayImage.extent.height, 1)
        overlayImage = resetOrigin(
            overlayImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        )
        return overlayImage.composited(over: image).cropped(to: extent)
    }

    private static func crop(_ image: CIImage, normalized: CGRect) -> CIImage {
        let extent = image.extent
        var rect = CGRect(
            x: extent.minX + normalized.minX * extent.width,
            y: extent.minY + (1 - normalized.maxY) * extent.height,
            width: normalized.width * extent.width,
            height: normalized.height * extent.height
        ).integral
        rect = rect.intersection(extent)
        guard rect.width > 1, rect.height > 1 else { return image }
        return image.cropped(to: rect)
    }

    private static func limit(_ image: CIImage, maxPixel: CGFloat?) -> CIImage {
        guard let maxPixel, maxPixel > 0 else { return image }
        let longest = max(image.extent.width, image.extent.height)
        guard longest > maxPixel else { return image }
        let scale = maxPixel / longest
        return resetOrigin(image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)))
    }

    private static func resetOrigin(_ image: CIImage) -> CIImage {
        let origin = image.extent.origin
        guard abs(origin.x) > 0.01 || abs(origin.y) > 0.01 else { return image }
        return image.transformed(by: CGAffineTransform(translationX: -origin.x, y: -origin.y))
    }
}
