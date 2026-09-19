import Foundation

/// Splits an encrypted blob into asset-sized parts, and puts them back together.
///
/// Needed because CloudKit caps a single `CKAsset` well below the size of a
/// long 4K video. Splitting happens on the ciphertext, so no key is involved
/// and the parts reveal nothing individually.
actor BlobPartSplitter {
    static let shared = BlobPartSplitter()

    private let copyChunkSize = 4 * 1024 * 1024

    /// Writes `source` out as numbered part files inside `directory`.
    ///
    /// - Returns: the part file URLs in index order.
    func split(
        fileAt source: URL,
        into directory: URL,
        partByteSize: Int64 = CloudBackupSchema.maximumPartByteSize
    ) throws -> [URL] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }

        var partURLs: [URL] = []
        var partIndex = 0

        while true {
            try Task.checkCancellation()
            let partURL = directory.appendingPathComponent("part-\(partIndex)")
            guard FileManager.default.createFile(atPath: partURL.path, contents: nil) else {
                throw SecurityError.transferFailed("Could not stage backup part \(partIndex).")
            }
            let output = try FileHandle(forWritingTo: partURL)

            var written: Int64 = 0
            do {
                while written < partByteSize {
                    try Task.checkCancellation()
                    let wanted = Int(min(Int64(copyChunkSize), partByteSize - written))
                    let chunk = try input.read(upToCount: wanted) ?? Data()
                    if chunk.isEmpty { break }
                    try output.write(contentsOf: chunk)
                    written += Int64(chunk.count)
                }
                try output.synchronize()
                try output.close()
            } catch {
                try? output.close()
                try? FileManager.default.removeItem(at: partURL)
                for url in partURLs { try? FileManager.default.removeItem(at: url) }
                throw error
            }

            if written == 0 {
                // Nothing left to read; an empty trailing part is not a part.
                try? FileManager.default.removeItem(at: partURL)
                break
            }

            partURLs.append(partURL)
            partIndex += 1
            if written < partByteSize { break }
        }

        return partURLs
    }

    /// Concatenates parts back into a single file, in index order.
    func join(parts: [URL], into destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        guard fm.createFile(atPath: destination.path, contents: nil) else {
            throw SecurityError.transferFailed("Could not create the restored file.")
        }

        let output = try FileHandle(forWritingTo: destination)
        do {
            for part in parts {
                try Task.checkCancellation()
                let input = try FileHandle(forReadingFrom: part)
                defer { try? input.close() }
                while true {
                    try Task.checkCancellation()
                    let chunk = try input.read(upToCount: copyChunkSize) ?? Data()
                    if chunk.isEmpty { break }
                    try output.write(contentsOf: chunk)
                }
            }
            try output.synchronize()
            try output.close()
        } catch {
            try? output.close()
            try? fm.removeItem(at: destination)
            throw error
        }

        try fm.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: destination.path
        )
    }
}
