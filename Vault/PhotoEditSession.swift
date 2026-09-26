import CoreGraphics
import PencilKit
import SwiftUI
import UIKit

enum AspectPreset: String, CaseIterable, Identifiable, Equatable {
    case free = "Free"
    case original = "Original"
    case square = "1:1"
    case fourThree = "4:3"
    case threeTwo = "3:2"
    case sixteenNine = "16:9"
    case nineSixteen = "9:16"

    var id: String { rawValue }

    /// Width / height in normalized crop space. Original is 1 so the crop matches the photo.
    func normalizedRatio(imageSize: CGSize) -> CGFloat? {
        switch self {
        case .free:
            return nil
        case .original:
            return 1
        case .square, .fourThree, .threeTwo, .sixteenNine, .nineSixteen:
            guard let ratio = pixelRatio, imageSize.width > 0, imageSize.height > 0 else { return nil }
            return ratio * imageSize.height / imageSize.width
        }
    }

    private var pixelRatio: CGFloat? {
        switch self {
        case .free, .original: nil
        case .square: 1
        case .fourThree: 4 / 3
        case .threeTwo: 3 / 2
        case .sixteenNine: 16 / 9
        case .nineSixteen: 9 / 16
        }
    }
}

enum RedactionStyle: String, CaseIterable, Identifiable, Equatable, Sendable {
    case blur = "Blur"
    case pixelate = "Pixelate"

    var id: String { rawValue }
}

struct RedactionStroke: Equatable, Sendable {
    var style: RedactionStyle
    var width: CGFloat
    var points: [CGPoint]

    func rotated(clockwise: Bool, widthScale: CGFloat) -> RedactionStroke {
        var copy = self
        copy.points = points.map { PhotoEditSession.rotateUnitPoint($0, clockwise: clockwise) }
        copy.width *= widthScale
        return copy
    }

    func flippedHorizontally() -> RedactionStroke {
        var copy = self
        copy.points = points.map { CGPoint(x: 1 - $0.x, y: $0.y) }
        return copy
    }

    func flippedVertically() -> RedactionStroke {
        var copy = self
        copy.points = points.map { CGPoint(x: $0.x, y: 1 - $0.y) }
        return copy
    }
}

struct PhotoLabel: Equatable, Identifiable, Sendable {
    static let minimumScale = 0.4
    static let maximumScale = 6.0

    var id = UUID()
    var text: String = ""
    var center = CGPoint(x: 0.5, y: 0.5)
    /// Multiplier on the default label size. 1 is the original size.
    var scale: Double = 1
    var red: Double = 1
    var green: Double = 0.58
    var blue: Double = 0
    var alpha: Double = 1

    var isVisible: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var color: Color {
        Color(red: red, green: green, blue: blue, opacity: alpha)
    }

    mutating func apply(_ color: Color) {
        let resolved = UIColor(color).resolvedColor(with: .current)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard resolved.getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
        red = Double(r)
        green = Double(g)
        blue = Double(b)
        alpha = Double(a)
    }
}

enum PhotoLabelMetrics {
    static func fontSize(text: String, in imageSize: CGSize, scale: Double) -> CGFloat {
        let longest = max(min(imageSize.width, imageSize.height), 1)
        let requested = longest * 0.08 * CGFloat(scale)
        return min(max(requested, 8), longest * 0.5)
    }

    static func uiFont(text: String, in imageSize: CGSize, scale: Double) -> UIFont {
        let size = fontSize(text: text, in: imageSize, scale: scale)
        let base = UIFont.systemFont(ofSize: size, weight: .semibold)
        guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: rounded, size: size)
    }

    static func textSize(text: String, in imageSize: CGSize, scale: Double) -> CGSize {
        let font = uiFont(text: text, in: imageSize, scale: scale)
        return (text as NSString).size(withAttributes: [.font: font])
    }
}

struct PhotoEditSession: Equatable {
    static let defaultCrop = CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9)
    static let minimumCropSize: CGFloat = 0.05

    var quarterTurns = 0
    var flipHorizontal = false
    var flipVertical = false
    var straighten: Double = 0
    var brightness: Double = 0
    var contrast: Double = 1
    var exposure: Double = 0
    var ink = PKDrawing()
    var redactions: [RedactionStroke] = []
    var labels: [PhotoLabel] = []
    var crop = PhotoEditSession.defaultCrop
    var aspect: AspectPreset = .free

    static let clockwiseUnitTransform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1, ty: 0)
    static let counterClockwiseUnitTransform = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1)
    static let horizontalFlipTransform = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1, ty: 0)
    static let verticalFlipTransform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 1)

    static func == (lhs: PhotoEditSession, rhs: PhotoEditSession) -> Bool {
        lhs.quarterTurns == rhs.quarterTurns
            && lhs.flipHorizontal == rhs.flipHorizontal
            && lhs.flipVertical == rhs.flipVertical
            && lhs.straighten == rhs.straighten
            && lhs.brightness == rhs.brightness
            && lhs.contrast == rhs.contrast
            && lhs.exposure == rhs.exposure
            && lhs.redactions == rhs.redactions
            && lhs.labels == rhs.labels
            && lhs.crop == rhs.crop
            && lhs.aspect == rhs.aspect
            && lhs.ink.dataRepresentation() == rhs.ink.dataRepresentation()
    }

    func copied() -> PhotoEditSession {
        var copy = self
        if let inkCopy = try? PKDrawing(data: ink.dataRepresentation()) {
            copy.ink = inkCopy
        }
        return copy
    }

    func orientedPixelSize(source: CGSize) -> CGSize {
        quarterTurns % 2 == 1
            ? CGSize(width: source.height, height: source.width)
            : source
    }

    static func rotateUnitPoint(_ point: CGPoint, clockwise: Bool) -> CGPoint {
        if clockwise {
            CGPoint(x: 1 - point.y, y: point.x)
        } else {
            CGPoint(x: point.y, y: 1 - point.x)
        }
    }

    static func rotateCrop(_ rect: CGRect, clockwise: Bool) -> CGRect {
        if clockwise {
            CGRect(x: 1 - rect.maxY, y: rect.minX, width: rect.height, height: rect.width)
        } else {
            CGRect(x: rect.minY, y: 1 - rect.maxX, width: rect.height, height: rect.width)
        }
    }

    mutating func rotate(clockwise: Bool, sourceSize: CGSize) {
        let before = orientedPixelSize(source: sourceSize)
        let widthScale = before.width / max(before.height, 1)
        quarterTurns = (quarterTurns + (clockwise ? 1 : 3)) % 4
        crop = Self.rotateCrop(crop, clockwise: clockwise)
        labels = labels.map { label in
            var label = label
            label.center = Self.rotateUnitPoint(label.center, clockwise: clockwise)
            return label
        }
        let transform = clockwise ? Self.clockwiseUnitTransform : Self.counterClockwiseUnitTransform
        ink = ink.transformed(using: transform)
        redactions = redactions.map { $0.rotated(clockwise: clockwise, widthScale: widthScale) }
    }

    mutating func flipHorizontally() {
        flipHorizontal.toggle()
        crop = CGRect(x: 1 - crop.maxX, y: crop.minY, width: crop.width, height: crop.height)
        labels = labels.map { label in
            var label = label
            label.center.x = 1 - label.center.x
            return label
        }
        ink = ink.transformed(using: Self.horizontalFlipTransform)
        redactions = redactions.map { $0.flippedHorizontally() }
    }

    mutating func flipVertically() {
        flipVertical.toggle()
        crop = CGRect(x: crop.minX, y: 1 - crop.maxY, width: crop.width, height: crop.height)
        labels = labels.map { label in
            var label = label
            label.center.y = 1 - label.center.y
            return label
        }
        ink = ink.transformed(using: Self.verticalFlipTransform)
        redactions = redactions.map { $0.flippedVertically() }
    }

    mutating func setAspect(_ preset: AspectPreset, imageSize: CGSize) {
        aspect = preset
        guard let ratio = preset.normalizedRatio(imageSize: imageSize) else { return }
        let center = CGPoint(x: crop.midX, y: crop.midY)
        var width: CGFloat = 1
        var height = width / ratio
        if height > 1 {
            height = 1
            width = height * ratio
        }
        width = min(width, 1)
        height = min(height, 1)
        let x = min(max(center.x - width / 2, 0), 1 - width)
        let y = min(max(center.y - height / 2, 0), 1 - height)
        crop = CGRect(x: x, y: y, width: width, height: height)
    }

    func resizedCrop(
        from start: CGRect,
        corner: CropHandleCorner,
        dx: CGFloat,
        dy: CGFloat,
        imageSize: CGSize
    ) -> CGRect {
        let minimum = Self.minimumCropSize
        var left = start.minX
        var top = start.minY
        var right = start.maxX
        var bottom = start.maxY

        switch corner {
        case .topLeft:
            left = clamp(left + dx, min: 0, max: right - minimum)
            top = clamp(top + dy, min: 0, max: bottom - minimum)
        case .topRight:
            right = clamp(right + dx, min: left + minimum, max: 1)
            top = clamp(top + dy, min: 0, max: bottom - minimum)
        case .bottomLeft:
            left = clamp(left + dx, min: 0, max: right - minimum)
            bottom = clamp(bottom + dy, min: top + minimum, max: 1)
        case .bottomRight:
            right = clamp(right + dx, min: left + minimum, max: 1)
            bottom = clamp(bottom + dy, min: top + minimum, max: 1)
        }

        var rect = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        if let ratio = aspect.normalizedRatio(imageSize: imageSize) {
            rect = forceAspect(rect, ratio: ratio, anchored: corner)
        }
        return rect
    }

    private func forceAspect(_ rect: CGRect, ratio: CGFloat, anchored: CropHandleCorner) -> CGRect {
        var width = rect.width
        var height = width / ratio
        if height > rect.height {
            height = rect.height
            width = height * ratio
        }

        var x = rect.minX
        var y = rect.minY
        switch anchored {
        case .topLeft:
            x = rect.maxX - width
            y = rect.maxY - height
        case .topRight:
            y = rect.maxY - height
        case .bottomLeft:
            x = rect.maxX - width
        case .bottomRight:
            break
        }

        x = clamp(x, min: 0, max: 1 - width)
        y = clamp(y, min: 0, max: 1 - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private func clamp(_ value: CGFloat, min: CGFloat, max: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, min), max)
    }
}

enum CropHandleCorner: CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight

    var id: Self { self }

    var title: String {
        switch self {
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }

    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }
}

struct PhotoEditHistory {
    var session = PhotoEditSession()
    private var stack: [PhotoEditSession] = []
    private var continuousKey: String?
    private let limit = 40

    var canUndo: Bool { !stack.isEmpty }

    mutating func undo() {
        guard let previous = stack.popLast() else { return }
        session = previous
        continuousKey = nil
    }

    mutating func pushDiscrete() {
        stack.append(session.copied())
        if stack.count > limit { stack.removeFirst() }
        continuousKey = nil
    }

    mutating func recordContinuousChange(
        key: String,
        restorePrior: (inout PhotoEditSession) -> Void
    ) {
        guard continuousKey != key else { return }
        var prior = session.copied()
        restorePrior(&prior)
        stack.append(prior)
        if stack.count > limit { stack.removeFirst() }
        continuousKey = key
    }

    mutating func discardUnchangedUndo() {
        guard let last = stack.last, last == session else { return }
        stack.removeLast()
        continuousKey = nil
    }

    mutating func reset() {
        pushDiscrete()
        session = PhotoEditSession()
    }
}
