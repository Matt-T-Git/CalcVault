import Foundation
import Photos
import UIKit
import UniformTypeIdentifiers

/// Decrypts a vault item to a protected temp file for Share / Save to Photos, then cleans up.
enum VaultTempExport {
    static func decryptToTempFile(_ item: VaultItem, store: VaultStore = .shared) async throws -> URL {
        var filename = item.displayName
        if (filename as NSString).pathExtension.isEmpty {
            let fallbackExtension = UTType(item.uti)?.preferredFilenameExtension
                ?? {
                    switch item.mediaType {
                    case .image: "jpg"
                    case .video: "mov"
                    case .file: "bin"
                    }
                }()
            filename = (filename as NSString).appendingPathExtension(fallbackExtension) ?? filename
        }
        let url = try await VaultTemporaryFiles.shared.makeURL(filename: filename)
        do {
            try await store.decryptItem(item, to: url)
        } catch {
            await VaultTemporaryFiles.shared.remove(url)
            throw error
        }
        return url
    }

    static func removeTempFile(_ url: URL?) {
        Task { await VaultTemporaryFiles.shared.remove(url) }
    }

    static func saveToPhotoLibrary(item: VaultItem, store: VaultStore = .shared) async throws {
        guard item.mediaType != .file else { throw SecurityError.unsupportedFile }
        let url = try await decryptToTempFile(item, store: store)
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
