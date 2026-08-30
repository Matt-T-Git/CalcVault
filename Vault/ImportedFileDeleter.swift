import Foundation

/// Deletes originals left behind in the Files app after an import.
///
/// The document picker opens items in place, so the URLs it hands back stay usable for the
/// lifetime of the process and can be removed once the encrypted copy is safely stored.
/// Not every location allows it: read-only providers and shared folders refuse the write, so
/// results are reported per file rather than as a single success or failure.
actor ImportedFileDeleter {
    static let shared = ImportedFileDeleter()

    struct Outcome: Sendable {
        var deleted: [String] = []
        var failed: [String] = []

        var isCompleteSuccess: Bool { failed.isEmpty && !deleted.isEmpty }
    }

    func deleteOriginals(at urls: [URL]) -> Outcome {
        var outcome = Outcome()
        for url in urls {
            let name = url.lastPathComponent
            if delete(url) {
                outcome.deleted.append(name)
            } else {
                outcome.failed.append(name)
            }
        }
        return outcome
    }

    private func delete(_ url: URL) -> Bool {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }

        guard FileManager.default.fileExists(atPath: url.path) else { return true }

        var coordinationError: NSError?
        var removalFailed = false
        // Coordinated deletion lets the file's provider tear down its own bookkeeping,
        // which matters for iCloud Drive and third-party File Providers.
        NSFileCoordinator().coordinate(
            writingItemAt: url,
            options: .forDeleting,
            error: &coordinationError
        ) { deletionURL in
            do {
                try FileManager.default.removeItem(at: deletionURL)
            } catch {
                removalFailed = true
            }
        }

        return coordinationError == nil && !removalFailed
    }
}
