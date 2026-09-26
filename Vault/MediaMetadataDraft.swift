import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Editable capture and credit fields stored in a photo, video, or audio file.
struct MediaMetadataDraft: Equatable, Sendable {
    var takenAt: Date?
    var make: String = ""
    var model: String = ""
    var software: String = ""
    var lens: String = ""
    var userComment: String = ""
    var title: String = ""
    var artist: String = ""
    var includeLocation = false
    var latitude: Double?
    var longitude: Double?

    var showsCameraFields: Bool
    var showsCreditFields: Bool

    static func fromImageData(_ data: Data) -> MediaMetadataDraft {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
            return MediaMetadataDraft(showsCameraFields: true, showsCreditFields: false)
        }

        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        let gps = properties[kCGImagePropertyGPSDictionary as String] as? [String: Any]

        var draft = MediaMetadataDraft(showsCameraFields: true, showsCreditFields: false)
        draft.takenAt = Self.parseExifDate(
            exif[kCGImagePropertyExifDateTimeOriginal as String] as? String
            ?? tiff[kCGImagePropertyTIFFDateTime as String] as? String
        )
        draft.make = tiff[kCGImagePropertyTIFFMake as String] as? String ?? ""
        draft.model = tiff[kCGImagePropertyTIFFModel as String] as? String ?? ""
        draft.software = tiff[kCGImagePropertyTIFFSoftware as String] as? String ?? ""
        draft.lens = exif[kCGImagePropertyExifLensModel as String] as? String ?? ""
        draft.userComment = exif[kCGImagePropertyExifUserComment as String] as? String ?? ""

        if let gps,
           let lat = Self.signedCoordinate(
            value: gps[kCGImagePropertyGPSLatitude as String],
            ref: gps[kCGImagePropertyGPSLatitudeRef as String] as? String,
            positive: "N"
           ),
           let lon = Self.signedCoordinate(
            value: gps[kCGImagePropertyGPSLongitude as String],
            ref: gps[kCGImagePropertyGPSLongitudeRef as String] as? String,
            positive: "E"
           ) {
            draft.includeLocation = true
            draft.latitude = lat
            draft.longitude = lon
        }
        return draft
    }

    func validatedLocation() throws -> (latitude: Double, longitude: Double)? {
        guard includeLocation else { return nil }
        guard let latitude, let longitude else {
            throw SecurityError.invalidMetadata(String(localized: "Enter both latitude and longitude, or turn location off."))
        }
        guard (-90...90).contains(latitude) else {
            throw SecurityError.invalidMetadata(String(localized: "Latitude must be between -90 and 90."))
        }
        guard (-180...180).contains(longitude) else {
            throw SecurityError.invalidMetadata(String(localized: "Longitude must be between -180 and 180."))
        }
        return (latitude, longitude)
    }

    static func parseExifDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        return makeExifFormatter().date(from: raw)
    }

    static func exifDateString(_ date: Date) -> String {
        makeExifFormatter().string(from: date)
    }

    static func iso6709(latitude: Double, longitude: Double) -> String {
        String(format: "%+08.4f%+09.4f/", latitude, longitude)
    }

    static func parseCoordinate(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-", trimmed != ".", trimmed != "-." else { return nil }
        return Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    static func coordinatePair(from text: String) -> (latitude: Double, longitude: Double)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let iso = coordinates(fromISO6709: trimmed),
           (-90...90).contains(iso.0),
           (-180...180).contains(iso.1) {
            return (latitude: iso.0, longitude: iso.1)
        }
        let parts = trimmed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2,
              let latitude = parseCoordinate(String(parts[0])),
              let longitude = parseCoordinate(String(parts[1])),
              (-90...90).contains(latitude),
              (-180...180).contains(longitude) else {
            return nil
        }
        return (latitude, longitude)
    }

    static func coordinates(fromISO6709 raw: String) -> (Double, Double)? {
        let pattern = #"^([+-]\d+\.?\d*)([+-]\d+\.?\d*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let latRange = Range(match.range(at: 1), in: raw),
              let lonRange = Range(match.range(at: 2), in: raw),
              let lat = Double(raw[latRange]),
              let lon = Double(raw[lonRange]) else {
            return nil
        }
        return (lat, lon)
    }

    private static func makeExifFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter
    }

    private static func signedCoordinate(value: Any?, ref: String?, positive: String) -> Double? {
        let number: Double?
        if let double = value as? Double {
            number = double
        } else if let numberValue = value as? NSNumber {
            number = numberValue.doubleValue
        } else {
            number = nil
        }
        guard let number else { return nil }
        return (ref == positive || ref == nil) ? number : -number
    }
}
