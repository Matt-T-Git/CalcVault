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

        let input = try FileChunkReader.open(source)
        defer { try? input.close() }
        var buffer = [UInt8](repeating: 0, count: copyChunkSize)

        var partURLs: [URL] = []
        var partIndex = 0

        while true {
            try Task.checkCancellation()
            let partURL = directory.appendingPathComponent("part-\(partIndex)")
            guard FileManager.default.createFile(atPath: partURL.path, contents: nil) else {
                throw SecurityError.transferFailed("Could not stage backup part \(partIndex).")
            }
            let output = try FileChunkReader.openForWriting(partURL)

            var written: Int64 = 0
            do {
                while written < partByteSize {
                    try Task.checkCancellation()
                    let wanted = Int(min(Int64(copyChunkSize), partByteSize - written))
                    let count = try FileChunkReader.readChunk(
                        from: input,
                        into: &buffer,
                        maxByteCount: wanted
                    )
                    if count == 0 { break }
                    try FileChunkReader.write(Data(buffer[0..<count]), to: output)
                    written += Int64(count)
                }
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

        let output = try FileChunkReader.openForWriting(destination)
        do {
            var buffer = [UInt8](repeating: 0, count: copyChunkSize)
            for part in parts {
                try Task.checkCancellation()
                let input = try FileChunkReader.open(part)
                defer { try? input.close() }
                while true {
                    try Task.checkCancellation()
                    let count = try FileChunkReader.readChunk(from: input, into: &buffer)
                    if count == 0 { break }
                    try FileChunkReader.write(Data(buffer[0..<count]), to: output)
                }
            }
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
