import Foundation
import Photos
import UIKit
import UniformTypeIdentifiers

/// Decrypts a vault item to a protected temp file for Share / Save to Photos, then cleans up.
enum VaultTempExport {
    static func decryptToTempFile(_ item: VaultItem) async throws -> URL {
        let data = try await VaultStore.shared.decryptItemData(item)
        let ext = UTType(item.uti)?.preferredFilenameExtension
            ?? (item.mediaType == .video ? "mov" : "jpg")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("calc-export-\(item.id.uuidString)")
            .appendingPathExtension(ext)
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    static func removeTempFile(_ url: URL?) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func saveToPhotoLibrary(item: VaultItem) async throws {
        let url = try await decryptToTempFile(item)
        defer { removeTempFile(url) }

        // Prompts on first use; a previous denial returns immediately without a prompt.
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw SecurityError.photoLibraryAccessDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                if item.mediaType == .video {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                } else {
                    PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
                }
            }, completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: SecurityError.encryptionFailed)
                }
            })
        }
    }
}
