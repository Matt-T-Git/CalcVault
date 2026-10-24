import AVFoundation
import Foundation
import UniformTypeIdentifiers

enum VideoMetadataWriter {
    static func draft(from url: URL) async -> MediaMetadataDraft {
        var draft = MediaMetadataDraft(showsCameraFields: true, showsCreditFields: true)
        let asset = AVURLAsset(url: url)
        do {
            let items = try await asset.load(.metadata) + (try await asset.load(.commonMetadata))
            for item in items {
                let key = item.commonKey?.rawValue ?? item.identifier?.rawValue ?? ""
                let lowered = key.lowercased()
                if lowered.contains("creationdate") || lowered.contains("creation_date"),
                   draft.takenAt == nil {
                    draft.takenAt = try await item.load(.dateValue)
                } else if lowered.contains("make"), draft.make.isEmpty {
                    draft.make = (try await item.load(.stringValue)) ?? ""
                } else if lowered.contains("model"), !lowered.contains("lens"), draft.model.isEmpty {
                    draft.model = (try await item.load(.stringValue)) ?? ""
                } else if lowered.contains("software"), draft.software.isEmpty {
                    draft.software = (try await item.load(.stringValue)) ?? ""
                } else if lowered.contains("title"), draft.title.isEmpty {
                    draft.title = (try await item.load(.stringValue)) ?? ""
                } else if lowered.contains("artist"), draft.artist.isEmpty {
                    draft.artist = (try await item.load(.stringValue)) ?? ""
                } else if lowered.contains("description"), draft.userComment.isEmpty {
                    draft.userComment = (try await item.load(.stringValue)) ?? ""
                } else if (lowered.contains("location") || lowered.contains("iso6709")),
                          !draft.includeLocation,
                          let value = try await item.load(.stringValue),
                          let coords = MediaMetadataDraft.coordinates(fromISO6709: value) {
                    draft.includeLocation = true
                    draft.latitude = coords.0
                    draft.longitude = coords.1
                }
            }
        } catch {
            return draft
        }
        return draft
    }

    static func applying(_ draft: MediaMetadataDraft, from inputURL: URL, to outputURL: URL, uti: UTType) async throws {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: inputURL)
        let existing = (try? await asset.load(.metadata)) ?? []
        let metadata = try mergedMetadata(existing: existing, draft: draft)

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw SecurityError.invalidMetadata(String(localized: "Could not save details for this file."))
        }
        session.metadata = metadata
        session.shouldOptimizeForNetworkUse = false

        let fileType = avFileType(for: uti)
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        try await session.export(to: outputURL, as: fileType)
    }

    /// Rewrites a video without location, camera make/model/lens/software, or capture dates.
    static func strippingCaptureDetails(from inputURL: URL, to outputURL: URL, uti: UTType) async throws {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: inputURL)
        let existing = (try? await asset.load(.metadata)) ?? []
        let metadata = existing.filter { !isCaptureDetail($0) }

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw SecurityError.invalidMetadata(String(localized: "Could not save details for this file."))
        }
        session.metadata = metadata
        session.shouldOptimizeForNetworkUse = false
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }
        try await session.export(to: outputURL, as: avFileType(for: uti))
    }

    private static func isCaptureDetail(_ item: AVMetadataItem) -> Bool {
        let identifier = item.identifier?.rawValue ?? ""
        let common = item.commonKey?.rawValue ?? ""
        let lowered = (identifier + " " + common).lowercased()
        if lowered.contains("iso6709") || lowered.contains("location") { return true }
        if lowered.contains("creationdate") || lowered.contains("creation_date") || lowered.contains("creation date") {
            return true
        }
        if lowered.contains("lens") || lowered.contains("software") { return true }
        if lowered.contains("make") || lowered.contains("model") { return true }
        return false
    }

    private static func mergedMetadata(
        existing: [AVMetadataItem],
        draft: MediaMetadataDraft
    ) throws -> [AVMetadataItem] {
        let managed: Set<String> = [
            AVMetadataIdentifier.quickTimeMetadataCreationDate.rawValue,
            AVMetadataIdentifier.quickTimeMetadataMake.rawValue,
            AVMetadataIdentifier.quickTimeMetadataModel.rawValue,
            AVMetadataIdentifier.quickTimeMetadataSoftware.rawValue,
            AVMetadataIdentifier.quickTimeMetadataLocationISO6709.rawValue,
            AVMetadataIdentifier.commonIdentifierCreationDate.rawValue,
            AVMetadataIdentifier.commonIdentifierTitle.rawValue,
            AVMetadataIdentifier.commonIdentifierArtist.rawValue,
            AVMetadataIdentifier.commonIdentifierDescription.rawValue
        ]

        var items = existing.filter { item in
            let identifier = item.identifier?.rawValue ?? ""
            let common = item.commonKey?.rawValue ?? ""
            let lowered = (identifier + common).lowercased()
            if managed.contains(identifier) { return false }
            if lowered.contains("iso6709") || lowered.contains("location") { return false }
            if lowered.contains("creationdate") || lowered.contains("creation_date") { return false }
            return true
        }

        if let takenAt = draft.takenAt {
            items.append(contentsOf: dateItems(takenAt))
        }
        appendString(&items, identifier: .quickTimeMetadataMake, value: draft.make)
        appendString(&items, identifier: .quickTimeMetadataModel, value: draft.model)
        appendString(&items, identifier: .quickTimeMetadataSoftware, value: draft.software)
        appendString(&items, identifier: .commonIdentifierTitle, value: draft.title)
        appendString(&items, identifier: .commonIdentifierArtist, value: draft.artist)
        appendString(&items, identifier: .commonIdentifierDescription, value: draft.userComment)

        if let location = try draft.validatedLocation() {
            appendString(
                &items,
                identifier: .quickTimeMetadataLocationISO6709,
                value: MediaMetadataDraft.iso6709(latitude: location.latitude, longitude: location.longitude)
            )
        }

        return items
    }

    private static func dateItems(_ date: Date) -> [AVMetadataItem] {
        [
            item(identifier: .quickTimeMetadataCreationDate, value: date as NSDate),
            item(identifier: .commonIdentifierCreationDate, value: date as NSDate)
        ]
    }

    private static func appendString(
        _ items: inout [AVMetadataItem],
        identifier: AVMetadataIdentifier,
        value: String
    ) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items.append(item(identifier: identifier, value: trimmed as NSString))
    }

    private static func item(identifier: AVMetadataIdentifier, value: NSCopying & NSObjectProtocol) -> AVMetadataItem {
        let metadata = AVMutableMetadataItem()
        metadata.identifier = identifier
        metadata.value = value
        if value is NSString {
            metadata.dataType = kCMMetadataBaseDataType_UTF8 as String
        }
        return metadata
    }

    private static func avFileType(for uti: UTType) -> AVFileType {
        if uti.conforms(to: .mpeg4Movie) { return .mp4 }
        if uti.conforms(to: .quickTimeMovie) { return .mov }
        if uti.conforms(to: .mpeg4Audio) || uti.conforms(to: .appleProtectedMPEG4Audio) { return .m4a }
        if uti.conforms(to: UTType("public.mpeg-4") ?? .mpeg4Movie) { return .mp4 }
        switch uti.preferredFilenameExtension?.lowercased() {
        case "mp4", "m4v": return .mp4
        case "m4a": return .m4a
        default: return .mov
        }
    }
}
