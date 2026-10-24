import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageMetadataWriter {
    /// Rewrites image metadata while copying pixel data from the original file.
    @concurrent
    static func applying(_ draft: MediaMetadataDraft, to data: Data) async throws -> Data {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) else {
            throw SecurityError.invalidBlob
        }

        let count = CGImageSourceGetCount(source)
        guard count > 0 else { throw SecurityError.invalidBlob }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            type,
            count,
            nil
        ) else {
            throw SecurityError.invalidMetadata(String(localized: "Could not save details for this image."))
        }

        var properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]) ?? [:]
        properties = try mergedProperties(properties, draft: draft)

        for index in 0..<count {
            let frameProperties = index == 0 ? properties as CFDictionary : nil
            CGImageDestinationAddImageFromSource(destination, source, index, frameProperties)
        }

        guard CGImageDestinationFinalize(destination) else {
            throw SecurityError.invalidMetadata(String(localized: "Could not save details for this image."))
        }
        return output as Data
    }

    /// Copies pixel data and drops location, camera make/model/lens/software, and capture dates.
    @concurrent
    static func strippingCaptureDetails(from data: Data) async throws -> Data {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) else {
            throw SecurityError.invalidBlob
        }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { throw SecurityError.invalidBlob }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type, count, nil) else {
            throw SecurityError.invalidMetadata(String(localized: "Could not save details for this image."))
        }

        let imageOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        for index in 0..<count {
            let properties = (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]) ?? [:]
            guard let image = CGImageSourceCreateImageAtIndex(source, index, imageOptions as CFDictionary) else {
                throw SecurityError.invalidBlob
            }
            // Adding the CGImage, not the source, is what drops the capture dictionaries.
            // A second JPEG pass uses the same quality as an in-app camera photo.
            CGImageDestinationAddImage(destination, image, keptProperties(from: properties) as CFDictionary)
        }

        guard CGImageDestinationFinalize(destination) else {
            throw SecurityError.invalidMetadata(String(localized: "Could not save details for this image."))
        }
        return output as Data
    }

    private static func keptProperties(from original: [String: Any]) -> [String: Any] {
        var properties: [String: Any] = [
            kCGImageDestinationLossyCompressionQuality as String: 0.92
        ]
        if let orientation = original[kCGImagePropertyOrientation as String] {
            properties[kCGImagePropertyOrientation as String] = orientation
        }
        let exif = original[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        if let comment = exif[kCGImagePropertyExifUserComment as String] {
            properties[kCGImagePropertyExifDictionary as String] = [
                kCGImagePropertyExifUserComment as String: comment
            ]
        }
        return properties
    }

    private static func mergedProperties(
        _ original: [String: Any],
        draft: MediaMetadataDraft
    ) throws -> [String: Any] {
        var properties = original
        var exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        var tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]

        if let takenAt = draft.takenAt {
            let stamp = MediaMetadataDraft.exifDateString(takenAt)
            exif[kCGImagePropertyExifDateTimeOriginal as String] = stamp
            exif[kCGImagePropertyExifDateTimeDigitized as String] = stamp
            tiff[kCGImagePropertyTIFFDateTime as String] = stamp
        } else {
            exif.removeValue(forKey: kCGImagePropertyExifDateTimeOriginal as String)
            exif.removeValue(forKey: kCGImagePropertyExifDateTimeDigitized as String)
            tiff.removeValue(forKey: kCGImagePropertyTIFFDateTime as String)
        }

        setString(draft.make, key: kCGImagePropertyTIFFMake as String, on: &tiff)
        setString(draft.model, key: kCGImagePropertyTIFFModel as String, on: &tiff)
        setString(draft.software, key: kCGImagePropertyTIFFSoftware as String, on: &tiff)
        setString(draft.lens, key: kCGImagePropertyExifLensModel as String, on: &exif)
        setString(draft.userComment, key: kCGImagePropertyExifUserComment as String, on: &exif)

        properties[kCGImagePropertyExifDictionary as String] = exif
        properties[kCGImagePropertyTIFFDictionary as String] = tiff

        if let location = try draft.validatedLocation() {
            properties[kCGImagePropertyGPSDictionary as String] = [
                kCGImagePropertyGPSLatitude as String: abs(location.latitude),
                kCGImagePropertyGPSLatitudeRef as String: location.latitude >= 0 ? "N" : "S",
                kCGImagePropertyGPSLongitude as String: abs(location.longitude),
                kCGImagePropertyGPSLongitudeRef as String: location.longitude >= 0 ? "E" : "W"
            ]
        } else {
            properties[kCGImagePropertyGPSDictionary as String] = kCFNull
        }

        return properties
    }

    private static func setString(_ value: String, key: String, on dictionary: inout [String: Any]) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            dictionary.removeValue(forKey: key)
        } else {
            dictionary[key] = trimmed
        }
    }
}
