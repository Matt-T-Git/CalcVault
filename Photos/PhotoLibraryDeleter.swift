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

    /// Limited photo access can import through the picker and still cannot delete.
    /// Offering deletion in that state always fails inside Photos.
    static func canDeleteOriginals(_ status: PHAuthorizationStatus) -> Bool {
        status == .authorized
    }

    /// Deletes the given assets, returning how many were removed.
    /// iOS presents its own confirmation. Cancelling it surfaces as `.cancelled`.
    @MainActor
    @discardableResult
    static func deleteAssets(localIdentifiers: [String]) async throws -> Int {
        guard !localIdentifiers.isEmpty else { return 0 }

        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard canDeleteOriginals(status) else {
            throw DeletionError.notAuthorized
        }

        // A default fetch excludes hidden assets, so anything imported from the Hidden
        // album would fail to resolve here.
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        let existing = PHAsset.fetchAssets(withLocalIdentifiers: localIdentifiers, options: options)
        guard existing.count > 0 else {
            throw DeletionError.assetsNotFound
        }
        let deletedCount = existing.count
        var assets: [PHAsset] = []
        existing.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }

        SnapshotShield.shared.setSystemPromptActive(true)
        defer { SnapshotShield.shared.setSystemPromptActive(false) }

        do {
            try await commitDeletion(assets as NSArray)
            return deletedCount
        } catch let error as NSError {
            if error.domain == PHPhotosErrorDomain,
               error.code == PHPhotosError.userCancelled.rawValue {
                throw DeletionError.cancelled
            }
            let accessDenied = error.domain == PHPhotosErrorDomain
                && (
                    error.code == PHPhotosError.accessUserDenied.rawValue
                        || error.code == PHPhotosError.accessRestricted.rawValue
                )
            if accessDenied {
                throw DeletionError.notAuthorized
            }
            throw DeletionError.failed(error.localizedDescription)
        }
    }

    /// Photos runs this block on its transaction queue. Forming it inside `deleteAssets`
    /// would keep the closure on the main actor, and Swift then traps with a queue assertion.
    private nonisolated static func commitDeletion(_ assets: NSArray) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        }
    }
}
