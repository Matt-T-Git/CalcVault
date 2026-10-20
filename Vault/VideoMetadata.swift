import Foundation
import AVFoundation
import UniformTypeIdentifiers

enum VideoMetadataReader {
    static func sections(
        from url: URL,
        byteCount: Int64,
        title: String = String(localized: "Video")
    ) async -> [ImageMetadataSection] {
        do {
            return try await readSections(from: url, byteCount: byteCount, title: title)
        } catch {
            return []
        }
    }

    private static func readSections(
        from url: URL,
        byteCount: Int64,
        title: String
    ) async throws -> [ImageMetadataSection] {
        let asset = AVURLAsset(url: url)
        var sections: [ImageMetadataSection] = []

        if let general = try await generalSection(asset: asset, byteCount: byteCount, title: title) {
            sections.append(general)
        }

        let formats = try await asset.load(.availableMetadataFormats)
        var cameraFields: [ImageMetadataField] = []
        var locationFields: [ImageMetadataField] = []
        var otherFields: [ImageMetadataField] = []

        for format in formats {
            let items = try await asset.loadMetadata(for: format)
            for item in items {
                guard let value = try await stringValue(for: item) else { continue }
                let key = item.commonKey?.rawValue
                    ?? item.identifier?.rawValue
                    ?? "Metadata"
                let label = friendlyLabel(for: key)

                if isLocationKey(key) {
                    locationFields.append(.init(label: label, value: value))
                } else if isCameraKey(key) {
                    cameraFields.append(.init(label: label, value: value))
                } else {
                    otherFields.append(.init(label: label, value: value))
                }
            }
        }

        // Also pull common metadata which is often richer on phone videos.
        let common = try await asset.load(.commonMetadata)
        for item in common {
            guard let value = try await stringValue(for: item) else { continue }
            let key = item.commonKey?.rawValue ?? "Metadata"
            let label = friendlyLabel(for: key)
            let field = ImageMetadataField(label: label, value: value)
            if isLocationKey(key) {
                if !locationFields.contains(where: { $0.label == label }) {
                    locationFields.append(field)
                }
            } else if isCameraKey(key) {
                if !cameraFields.contains(where: { $0.label == label }) {
                    cameraFields.append(field)
                }
            } else if !otherFields.contains(where: { $0.label == label && $0.value == value }) {
                otherFields.append(field)
            }
        }

        if !cameraFields.isEmpty {
            sections.append(.init(title: String(localized: "Camera"), fields: uniqueFields(cameraFields)))
        }
        if !locationFields.isEmpty {
            sections.append(.init(title: String(localized: "Location"), fields: uniqueFields(locationFields)))
        }
        if !otherFields.isEmpty {
            sections.append(.init(title: String(localized: "Details"), fields: uniqueFields(otherFields).prefix(20).map { $0 }))
        }

        return sections
    }

    private static func generalSection(
        asset: AVURLAsset,
        byteCount: Int64,
        title: String
    ) async throws -> ImageMetadataSection? {
        var fields: [ImageMetadataField] = []

        let duration = try await asset.load(.duration)
        if duration.isNumeric, !duration.isIndefinite {
            fields.append(.init(label: String(localized: "Duration"), value: formatDuration(duration.seconds)))
        }

        if let track = try await asset.loadTracks(withMediaType: .video).first {
            let size = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let rendered = size.applying(transform)
            let width = abs(rendered.width)
            let height = abs(rendered.height)
            if width > 0, height > 0 {
                fields.append(.init(label: String(localized: "Resolution"), value: "\(Int(width)) × \(Int(height))"))
            }

            let fps = try await track.load(.nominalFrameRate)
            if fps > 0 {
                fields.append(.init(label: String(localized: "Frame rate"), value: String(format: "%.2f fps", fps)))
            }

            let bitrate = try await track.load(.estimatedDataRate)
            if bitrate > 0 {
                fields.append(.init(label: String(localized: "Video bitrate"), value: ByteCountFormatter.string(fromByteCount: Int64(bitrate / 8), countStyle: .memory) + "/s"))
            }
        }

        fields.append(.init(
            label: String(localized: "File size"),
            value: ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
        ))

        return fields.isEmpty ? nil : ImageMetadataSection(title: title, fields: fields)
    }

    private static func stringValue(for item: AVMetadataItem) async throws -> String? {
        if let date = try await item.load(.dateValue) {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        if let number = try await item.load(.numberValue) {
            return number.stringValue
        }
        if let string = try await item.load(.stringValue), !string.isEmpty {
            return string
        }
        if let data = try await item.load(.dataValue), !data.isEmpty {
            // Skip opaque blobs.
            return nil
        }
        return nil
    }

    /// Compact playback length for metadata and grid badges (`1:05`, `1:02:03`).
    static func formatDuration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    private static func friendlyLabel(for key: String) -> String {
        let lowered = key.lowercased()
        if lowered.contains("creationdate") || lowered.contains("creation_date") { return String(localized: "Created") }
        if lowered.contains("make") { return String(localized: "Make") }
        if lowered.contains("model") { return String(localized: "Model") }
        if lowered.contains("software") { return String(localized: "Software") }
        if lowered.contains("location") || lowered.contains("iso6709") { return String(localized: "Location") }
        if lowered.contains("artist") { return String(localized: "Artist") }
        if lowered.contains("description") { return String(localized: "Description") }
        if lowered.contains("title") { return String(localized: "Title") }
        if let last = key.split(separator: "/").last {
            return last
                .replacingOccurrences(of: "com.apple.quicktime.", with: "")
                .replacingOccurrences(of: "-", with: " ")
                .capitalized
        }
        return key
    }

    private static func isLocationKey(_ key: String) -> Bool {
        let lowered = key.lowercased()
        return lowered.contains("location") || lowered.contains("iso6709") || lowered.contains("gps")
    }

    private static func isCameraKey(_ key: String) -> Bool {
        let lowered = key.lowercased()
        return lowered.contains("make")
            || lowered.contains("model")
            || lowered.contains("software")
            || lowered.contains("lens")
            || lowered.contains("camera")
    }

    private static func uniqueFields(_ fields: [ImageMetadataField]) -> [ImageMetadataField] {
        var seen = Set<String>()
        var result: [ImageMetadataField] = []
        for field in fields {
            let token = field.label + "|" + field.value
            if seen.insert(token).inserted {
                result.append(field)
            }
        }
        return result
    }
}
