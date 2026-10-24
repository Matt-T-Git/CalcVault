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
                    case .audio: audioFallbackExtension(for: item.uti)
                    case .file: "bin"
                    case .password: "json"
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

    /// Prepares an all-or-nothing group for the share sheet. If any decrypt fails, every
    /// plaintext URL already created by this attempt is removed before the error escapes.
    static func decryptToTempFiles(
        _ items: [VaultItem],
        store: VaultStore = .shared
    ) async throws -> [URL] {
        var urls: [URL] = []
        do {
            for item in items {
                try Task.checkCancellation()
                urls.append(try await decryptToTempFile(item, store: store))
            }
            return urls
        } catch {
            for url in urls {
                await VaultTemporaryFiles.shared.remove(url)
            }
            throw error
        }
    }

    static func removeTempFile(_ url: URL?) {
        Task { await VaultTemporaryFiles.shared.remove(url) }
    }

    static func removeTempFiles(_ urls: [URL]) async {
        for url in urls {
            await VaultTemporaryFiles.shared.remove(url)
        }
    }

    static func saveToPhotoLibrary(item: VaultItem, store: VaultStore = .shared) async throws {
        guard item.mediaType.supportsPhotos else { throw SecurityError.unsupportedFile }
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

    private static func audioFallbackExtension(for uti: String) -> String {
        let type = UTType(uti)
        if type?.conforms(to: .mp3) == true { return "mp3" }
        if type?.conforms(to: .wav) == true { return "wav" }
        if type?.conforms(to: .aiff) == true { return "aiff" }
        return "m4a"
    }
}
