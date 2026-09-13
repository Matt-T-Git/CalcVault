import Photos
import Foundation

enum PhotoLibraryDeleter {
    enum DeletionError: Error, LocalizedError {
        case notAuthorized
        case assetsNotFound
        case cancelled
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .notAuthorized:
                String(localized: "Full photo library access is required to delete originals. Enable it in Settings.")
            case .assetsNotFound:
                String(localized: "Could not find the original items in the photo library.")
            case .cancelled:
                String(localized: "Deletion cancelled.")
            case .failed(let reason):
                String(localized: "Could not delete originals: \(reason)")
            }
        }
    }

    /// Deletes the given assets, returning how many were removed.
    /// iOS presents its own confirmation; cancelling it surfaces as `.cancelled`.
    @MainActor
    @discardableResult
    static func deleteAssets(localIdentifiers: [String]) async throws -> Int {
        guard !localIdentifiers.isEmpty else { return 0 }

        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard status == .authorized || status == .limited else {
            throw DeletionError.notAuthorized
        }

        // A default PHFetchOptions excludes hidden assets, so anything imported from the
        // Hidden album would silently fail to resolve here.
        let options = PHFetchOptions()
        options.includeHiddenAssets = true

        let result = PHAsset.fetchAssets(withLocalIdentifiers: localIdentifiers, options: options)
        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }

        guard !assets.isEmpty else {
            throw DeletionError.assetsNotFound
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }
            return assets.count
        } catch let error as NSError {
            if error.domain == PHPhotosErrorDomain,
               error.code == PHPhotosError.userCancelled.rawValue {
                throw DeletionError.cancelled
            }
            throw DeletionError.failed(error.localizedDescription)
        }
    }
}
