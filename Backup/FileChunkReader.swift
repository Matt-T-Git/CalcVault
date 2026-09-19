import Foundation
import System

/// Sequential reads of regular files that do not go through `FileHandle`.
///
/// `FileHandle.read(upToCount:)` is a thin overlay on `NSFileHandle`. On a
/// real device that overlay can raise `NSFileHandleOperationException` —
/// commonly against `FileProtectionType.complete` files — instead of
/// throwing. Swift `do/catch` cannot catch an Objective-C exception, so the
/// process dies on the `read` line. POSIX `read(2)` reports the same
/// conditions as `Errno`, which we can surface.
enum FileChunkReader {
    static let defaultChunkByteSize = 1024 * 1024

    static func forEachChunk(
        ofFileAt url: URL,
        byteSize: Int = defaultChunkByteSize,
        _ body: (Data) throws -> Void
    ) throws {
        let fd = try open(url)
        defer { try? fd.close() }
        var buffer = [UInt8](repeating: 0, count: max(byteSize, 1))
        while true {
            try Task.checkCancellation()
            let count = try readChunk(from: fd, into: &buffer)
            if count == 0 { break }
            try body(Data(buffer[0..<count]))
        }
    }

    static func open(_ url: URL) throws -> FileDescriptor {
        do {
            return try url.withUnsafeFileSystemRepresentation { pointer in
                guard let pointer else { throw SecurityError.fileUnreadable }
                return try FileDescriptor.open(
                    FilePath(String(cString: pointer)),
                    .readOnly
                )
            }
        } catch let error as Errno {
            throw mapped(error)
        }
    }

    static func openForWriting(_ url: URL) throws -> FileDescriptor {
        do {
            return try url.withUnsafeFileSystemRepresentation { pointer in
                guard let pointer else { throw SecurityError.fileUnreadable }
                return try FileDescriptor.open(
                    FilePath(String(cString: pointer)),
                    .writeOnly,
                    options: [.truncate]
                )
            }
        } catch let error as Errno {
            throw mapped(error)
        }
    }

    static func write(_ data: Data, to fd: FileDescriptor) throws {
        guard !data.isEmpty else { return }
        do {
            try data.withUnsafeBytes { raw in
                var offset = 0
                while offset < raw.count {
                    let slice = UnsafeRawBufferPointer(
                        rebasing: raw[offset..<raw.count]
                    )
                    let count = try fd.write(slice)
                    if count == 0 { throw SecurityError.fileUnreadable }
                    offset += count
                }
            }
        } catch let error as Errno {
            throw mapped(error)
        }
    }

    static func readChunk(
        from fd: FileDescriptor,
        into buffer: inout [UInt8],
        maxByteCount: Int? = nil
    ) throws -> Int {
        let length = min(buffer.count, maxByteCount ?? buffer.count)
        guard length > 0 else { return 0 }
        do {
            return try buffer.withUnsafeMutableBytes { raw in
                try fd.read(
                    into: UnsafeMutableRawBufferPointer(rebasing: raw.prefix(length))
                )
            }
        } catch let error as Errno {
            throw mapped(error)
        }
    }

    private static func mapped(_ error: Errno) -> SecurityError {
        switch error {
        case .noSuchFileOrDirectory:
            .fileNotFound
        default:
            .fileUnreadable
        }
    }
}
