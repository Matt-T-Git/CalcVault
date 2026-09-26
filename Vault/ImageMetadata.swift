import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ImageMetadataField: Identifiable, Hashable {
    let id = UUID()
    let label: String
    let value: String
}

struct ImageMetadataSection: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let fields: [ImageMetadataField]
}

enum ImageMetadataReader {
    static func sections(from data: Data) -> [ImageMetadataSection] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return []
        }

        var sections: [ImageMetadataSection] = []

        if let general = generalFields(from: properties, data: data) {
            sections.append(general)
        }
        if let exif = dictionaryFields(
            title: String(localized: "Camera"),
            dict: properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
            keys: [
                (kCGImagePropertyExifDateTimeOriginal, String(localized: "Taken")),
                (kCGImagePropertyExifLensModel, String(localized: "Lens")),
                (kCGImagePropertyExifFocalLength, String(localized: "Focal length")),
                (kCGImagePropertyExifFNumber, String(localized: "Aperture")),
                (kCGImagePropertyExifExposureTime, String(localized: "Exposure")),
                (kCGImagePropertyExifISOSpeedRatings, String(localized: "ISO")),
                (kCGImagePropertyExifFlash, String(localized: "Flash")),
                (kCGImagePropertyExifWhiteBalance, String(localized: "White balance")),
                (kCGImagePropertyExifPixelXDimension, String(localized: "Width")),
                (kCGImagePropertyExifPixelYDimension, String(localized: "Height"))
            ]
        ) {
            sections.append(exif)
        }
        if let tiff = dictionaryFields(
            title: String(localized: "Device"),
            dict: properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
            keys: [
                (kCGImagePropertyTIFFMake, String(localized: "Make")),
                (kCGImagePropertyTIFFModel, String(localized: "Model")),
                (kCGImagePropertyTIFFSoftware, String(localized: "Software")),
                (kCGImagePropertyTIFFOrientation, String(localized: "Orientation"))
            ]
        ) {
            sections.append(tiff)
        }
        if let gps = gpsFields(from: properties[kCGImagePropertyGPSDictionary] as? [CFString: Any]) {
            sections.append(gps)
        }

        return sections
    }

    private static func generalFields(from properties: [CFString: Any], data: Data) -> ImageMetadataSection? {
        var fields: [ImageMetadataField] = []

        if let width = properties[kCGImagePropertyPixelWidth] {
            fields.append(.init(label: String(localized: "Width"), value: "\(formatNumber(width)) px"))
        }
        if let height = properties[kCGImagePropertyPixelHeight] {
            fields.append(.init(label: String(localized: "Height"), value: "\(formatNumber(height)) px"))
        }
        if let colorModel = properties[kCGImagePropertyColorModel] as? String {
            fields.append(.init(label: String(localized: "Color model"), value: colorModel))
        }
        if let dpi = properties[kCGImagePropertyDPIWidth] {
            fields.append(.init(label: String(localized: "DPI"), value: formatNumber(dpi)))
        }
        fields.append(.init(label: String(localized: "File size"), value: ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)))

        return fields.isEmpty ? nil : ImageMetadataSection(title: String(localized: "Image"), fields: fields)
    }

    private static func dictionaryFields(
        title: String,
        dict: [CFString: Any]?,
        keys: [(CFString, String)]
    ) -> ImageMetadataSection? {
        guard let dict else { return nil }
        var fields: [ImageMetadataField] = []
        for (key, label) in keys {
            guard let raw = dict[key] else { continue }
            let value = formatValue(raw, key: key)
            guard !value.isEmpty else { continue }
            fields.append(.init(label: label, value: value))
        }
        return fields.isEmpty ? nil : ImageMetadataSection(title: title, fields: fields)
    }

    private static func gpsFields(from dict: [CFString: Any]?) -> ImageMetadataSection? {
        guard let dict else { return nil }
        var fields: [ImageMetadataField] = []

        if let lat = coordinate(
            value: dict[kCGImagePropertyGPSLatitude],
            ref: dict[kCGImagePropertyGPSLatitudeRef] as? String,
            positive: "N"
        ),
           let lon = coordinate(
            value: dict[kCGImagePropertyGPSLongitude],
            ref: dict[kCGImagePropertyGPSLongitudeRef] as? String,
            positive: "E"
           ) {
            fields.append(.init(label: String(localized: "Coordinates"), value: String(format: "%.5f, %.5f", lat, lon)))
        }
        if let altitude = dict[kCGImagePropertyGPSAltitude] {
            fields.append(.init(label: String(localized: "Altitude"), value: "\(formatNumber(altitude)) m"))
        }
        if let speed = dict[kCGImagePropertyGPSSpeed] {
            fields.append(.init(label: String(localized: "Speed"), value: formatNumber(speed)))
        }

        return fields.isEmpty ? nil : ImageMetadataSection(title: String(localized: "Location"), fields: fields)
    }

    private static func coordinate(value: Any?, ref: String?, positive: String) -> Double? {
        guard let number = doubleValue(value) else { return nil }
        let signed = (ref == positive || ref == nil) ? number : -number
        return signed
    }

    private static func formatValue(_ value: Any, key: CFString) -> String {
        if key == kCGImagePropertyExifExposureTime, let number = doubleValue(value) {
            if number < 1 {
                return "1/\(max(1, Int((1 / number).rounded()))) s"
            }
            return "\(formatNumber(number)) s"
        }
        if key == kCGImagePropertyExifFNumber, let number = doubleValue(value) {
            return "ƒ/\(formatNumber(number))"
        }
        if key == kCGImagePropertyExifFocalLength, let number = doubleValue(value) {
            return "\(formatNumber(number)) mm"
        }
        if key == kCGImagePropertyExifISOSpeedRatings {
            if let array = value as? [Any], let first = array.first {
                return formatNumber(first)
            }
        }
        if key == kCGImagePropertyExifFlash, let number = intValue(value) {
            return (number & 1) == 1 ? String(localized: "Fired") : String(localized: "Did not fire")
        }
        if key == kCGImagePropertyExifWhiteBalance, let number = intValue(value) {
            return number == 0 ? String(localized: "Auto") : String(localized: "Manual")
        }
        if key == kCGImagePropertyTIFFOrientation, let number = intValue(value) {
            return orientationDescription(for: number) ?? formatNumber(value)
        }
        if let array = value as? [Any] {
            return array.map(formatNumber).joined(separator: ", ")
        }
        return formatNumber(value)
    }

    static func orientationDescription(for value: Int) -> String? {
        switch value {
        case 1: String(localized: "Normal")
        case 2: String(localized: "Flipped horizontally")
        case 3: String(localized: "Upside down")
        case 4: String(localized: "Flipped vertically")
        case 5: String(localized: "Rotated left, flipped")
        case 6: String(localized: "Rotated right")
        case 7: String(localized: "Rotated right, flipped")
        case 8: String(localized: "Rotated left")
        default: nil
        }
    }

    private static func formatNumber(_ value: Any) -> String {
        if let number = value as? NSNumber {
            let double = number.doubleValue
            if double.rounded() == double {
                return String(Int(double))
            }
            return String(format: "%g", double)
        }
        if let string = value as? String {
            return string
        }
        return String(describing: value)
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    private static func intValue(_ value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }
}
