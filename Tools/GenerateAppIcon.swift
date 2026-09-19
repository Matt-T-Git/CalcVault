// Renders the app icon as flat vector shapes — no gradients, gloss or shadows.
// Run from the repo root:  swift Tools/GenerateAppIcon.swift
//
// Writes the default orange AppIcon plus one alternate icon per App Color.
// Kept in the repo so the icon can be adjusted by editing values rather than an image editor.
// Not part of the app target.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let canvas: CGFloat = 1024
let bodyDark = CGColor(red: 0.09, green: 0.10, blue: 0.12, alpha: 1)
let displayDark = CGColor(red: 0.04, green: 0.045, blue: 0.055, alpha: 1)
let keyGray = CGColor(red: 0.24, green: 0.26, blue: 0.30, alpha: 1)
let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

struct IconAccent {
    let name: String
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let darkGlyph: Bool
    let isDefault: Bool

    var color: CGColor {
        CGColor(red: red, green: green, blue: blue, alpha: 1)
    }

    var assetName: String {
        isDefault ? "AppIcon" : "AppIcon\(name)"
    }
}

/// Matches `AppAccent` RGB and glyph contrast.
let accents = [
    IconAccent(name: "Orange", red: 1.00, green: 0.58, blue: 0.00, darkGlyph: true, isDefault: true),
    IconAccent(name: "Red", red: 0.86, green: 0.16, blue: 0.18, darkGlyph: false, isDefault: false),
    IconAccent(name: "Blue", red: 0.20, green: 0.50, blue: 1.00, darkGlyph: false, isDefault: false),
    IconAccent(name: "Teal", red: 0.10, green: 0.74, blue: 0.68, darkGlyph: true, isDefault: false),
    IconAccent(name: "Green", red: 0.22, green: 0.74, blue: 0.35, darkGlyph: true, isDefault: false),
    IconAccent(name: "Purple", red: 0.69, green: 0.36, blue: 0.92, darkGlyph: false, isDefault: false),
    IconAccent(name: "Pink", red: 1.00, green: 0.22, blue: 0.48, darkGlyph: false, isDefault: false),
]

enum Glyph {
    case plus, minus, multiply, divide
}

func renderIcon(accent: IconAccent) -> CGImage {
    guard let context = CGContext(
        data: nil,
        width: Int(canvas),
        height: Int(canvas),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else {
        fatalError("Could not create bitmap context")
    }

    context.translateBy(x: 0, y: canvas)
    context.scaleBy(x: 1, y: -1)
    context.interpolationQuality = .high
    context.setAllowsAntialiasing(true)

    func fillRoundedRect(_ rect: CGRect, radius: CGFloat, color: CGColor) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.addPath(path)
        context.setFillColor(color)
        context.fillPath()
    }

    func stroke(from start: CGPoint, to end: CGPoint, color: CGColor, width: CGFloat) {
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.move(to: start)
        context.addLine(to: end)
        context.strokePath()
    }

    func fillCircle(center: CGPoint, radius: CGFloat, color: CGColor) {
        context.setFillColor(color)
        context.fillEllipse(in: CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        ))
    }

    context.setFillColor(accent.color)
    context.fill(CGRect(x: 0, y: 0, width: canvas, height: canvas))

    let body = CGRect(x: 148, y: 128, width: 728, height: 768)
    fillRoundedRect(body, radius: 132, color: bodyDark)

    let contentInset: CGFloat = 60
    let contentX = body.minX + contentInset
    let contentWidth = body.width - contentInset * 2

    let display = CGRect(x: contentX, y: body.minY + 56, width: contentWidth, height: 120)
    fillRoundedRect(display, radius: 40, color: displayDark)

    let keyGap: CGFloat = 40
    let keysTop = display.maxY + 44
    let keysBottom = body.maxY - 56
    let keyHeight = (keysBottom - keysTop - keyGap) / 2
    let keyWidth = (contentWidth - keyGap) / 2
    let keyRadius: CGFloat = 58
    let glyphWidth: CGFloat = 26
    let arm: CGFloat = 50
    let glyphOnAccent = accent.darkGlyph ? bodyDark : white

    let layout: [(glyph: Glyph, column: Int, row: Int, isAccent: Bool)] = [
        (.plus, 0, 0, false),
        (.minus, 1, 0, false),
        (.multiply, 0, 1, false),
        (.divide, 1, 1, true),
    ]

    for key in layout {
        let rect = CGRect(
            x: contentX + CGFloat(key.column) * (keyWidth + keyGap),
            y: keysTop + CGFloat(key.row) * (keyHeight + keyGap),
            width: keyWidth,
            height: keyHeight
        )
        fillRoundedRect(rect, radius: keyRadius, color: key.isAccent ? accent.color : keyGray)

        let center = CGPoint(x: rect.midX, y: rect.midY)
        let glyphColor = key.isAccent ? glyphOnAccent : white

        switch key.glyph {
        case .plus:
            stroke(from: CGPoint(x: center.x - arm, y: center.y), to: CGPoint(x: center.x + arm, y: center.y), color: glyphColor, width: glyphWidth)
            stroke(from: CGPoint(x: center.x, y: center.y - arm), to: CGPoint(x: center.x, y: center.y + arm), color: glyphColor, width: glyphWidth)
        case .minus:
            stroke(from: CGPoint(x: center.x - arm, y: center.y), to: CGPoint(x: center.x + arm, y: center.y), color: glyphColor, width: glyphWidth)
        case .multiply:
            let diagonal = arm * 0.76
            stroke(from: CGPoint(x: center.x - diagonal, y: center.y - diagonal), to: CGPoint(x: center.x + diagonal, y: center.y + diagonal), color: glyphColor, width: glyphWidth)
            stroke(from: CGPoint(x: center.x - diagonal, y: center.y + diagonal), to: CGPoint(x: center.x + diagonal, y: center.y - diagonal), color: glyphColor, width: glyphWidth)
        case .divide:
            stroke(from: CGPoint(x: center.x - arm, y: center.y), to: CGPoint(x: center.x + arm, y: center.y), color: glyphColor, width: glyphWidth)
            fillCircle(center: CGPoint(x: center.x, y: center.y - 42), radius: 15, color: glyphColor)
            fillCircle(center: CGPoint(x: center.x, y: center.y + 42), radius: 15, color: glyphColor)
        }
    }

    guard let image = context.makeImage() else {
        fatalError("Could not render \(accent.assetName)")
    }
    return image
}

func writePNG(_ image: CGImage, to url: URL) {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        fatalError("Could not create \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fatalError("Could not write \(url.path)")
    }
}

func writeContentsJSON(in directory: URL) {
    let json = """
    {
      "images" : [
        {
          "filename" : "CalcIcon.png",
          "idiom" : "universal",
          "platform" : "ios",
          "size" : "1024x1024"
        }
      ],
      "info" : {
        "author" : "xcode",
        "version" : 1
      }
    }

    """
    try! json.write(to: directory.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
}

let catalog = URL(fileURLWithPath: "Resources/Assets.xcassets")
for accent in accents {
    let set = catalog.appendingPathComponent("\(accent.assetName).appiconset")
    writePNG(renderIcon(accent: accent), to: set.appendingPathComponent("CalcIcon.png"))
    writeContentsJSON(in: set)
    print("Wrote \(set.path)")
}
