import Foundation
import UniformTypeIdentifiers

/// Downloads one http or https file into the vault's protected temp folder.
enum RemoteFileDownloader {
    struct File: Sendable {
        let url: URL
        let displayName: String
        let contentType: UTType
    }

    enum Policy: Sendable {
        /// Add from Link. HTML and other non-media responses are rejected.
        case imageOrVideo
        /// Browser save. Any downloaded file is kept, including documents.
        case anyFile
    }

    static func download(
        _ raw: String,
        policy: Policy,
        onProgress: @escaping @Sendable (Double?) -> Void = { _ in }
    ) async throws -> File {
        let remote = try validatedURL(from: raw)
        try Task.checkCancellation()
        let downloaded = try await transfer(remote, onProgress: onProgress)
        defer { try? FileManager.default.removeItem(at: downloaded.fileURL) }

        try Task.checkCancellation()
        guard (200..<300).contains(downloaded.statusCode) else {
            throw SecurityError.linkDownloadFailed
        }
        let byteCount = (try? downloaded.fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard byteCount > 0 else { throw SecurityError.linkDownloadFailed }

        let header = try Self.readHeader(from: downloaded.fileURL)
        let proposedName = filename(from: downloaded.contentDisposition, url: downloaded.finalURL)
        let type = detectedType(
            mime: downloaded.mimeType,
            filename: proposedName,
            header: Data(header)
        )
        if policy == .imageOrVideo {
            let isMedia = type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .video)
            let looksLikeHTML = type.conforms(to: .html) || type.conforms(to: .xml) || downloaded.mimeType == "text/html"
            guard isMedia, !looksLikeHTML else { throw SecurityError.linkNotMedia }
        }

        let displayName = proposedName.isEmpty
            ? fallbackName(for: type)
            : proposedName
        let destination = try await VaultTemporaryFiles.shared.makeURL(filename: displayName)
        do {
            try FileManager.default.copyItem(at: downloaded.fileURL, to: destination)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: destination.path
            )
        } catch {
            await VaultTemporaryFiles.shared.remove(destination)
            throw SecurityError.linkDownloadFailed
        }
        return File(url: destination, displayName: displayName, contentType: type)
    }

    static func validatedURL(from raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            throw SecurityError.linkDownloadFailed
        }
        return url
    }

    static func filename(from contentDisposition: String?, url: URL) -> String {
        if let contentDisposition, let parsed = contentDispositionFilename(contentDisposition) {
            let cleaned = sanitize(parsed)
            if !cleaned.isEmpty { return cleaned }
        }
        let last = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        let cleaned = sanitize(last)
        if cleaned.isEmpty || cleaned == "/" { return "" }
        return cleaned
    }

    static func detectedType(mime: String?, filename: String, header: Data) -> UTType {
        if let mime,
           mime != "application/octet-stream",
           let type = UTType(mimeType: mime),
           type != .data {
            return type
        }
        let ext = (filename as NSString).pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
            return type
        }
        return sniffedType(header) ?? .data
    }

    private static func transfer(
        _ url: URL,
        onProgress: @escaping @Sendable (Double?) -> Void
    ) async throws -> TransferResult {
        let delegate = TransferDelegate(onProgress: onProgress)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.begin(session: session, url: url, continuation: continuation)
            }
        } onCancel: {
            delegate.cancel()
        }
    }

    private static func fallbackName(for type: UTType) -> String {
        let date = Date().formatted(date: .abbreviated, time: .shortened)
        if type.conforms(to: .image) { return "Photo \(date).jpg" }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return "Video \(date).mov" }
        let ext = type.preferredFilenameExtension ?? "bin"
        return "File \(date).\(ext)"
    }

    private static func contentDispositionFilename(_ header: String) -> String? {
        let parts = header.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        if let encoded = parts.first(where: { $0.lowercased().hasPrefix("filename*=") }) {
            let value = encoded.dropFirst("filename*=".count)
            let encodedName = value.split(separator: "''", maxSplits: 1).last.map(String.init) ?? String(value)
            let decoded = encodedName.removingPercentEncoding ?? encodedName
            let trimmed = decoded.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if !trimmed.isEmpty { return trimmed }
        }
        if let plain = parts.first(where: { $0.lowercased().hasPrefix("filename=") }) {
            var value = String(plain.dropFirst("filename=".count))
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value.removeFirst()
                value.removeLast()
            }
            if !value.isEmpty { return value }
        }
        return nil
    }

    private static func sanitize(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned != ".", cleaned != ".." else { return "" }
        return String(cleaned.prefix(180))
    }

    private static func readHeader(from url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: 64) ?? Data()
    }

    private static func sniffedType(_ header: Data) -> UTType? {
        if header.starts(with: [0xFF, 0xD8, 0xFF]) { return .jpeg }
        if header.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return .png }
        if header.starts(with: Data("GIF8".utf8)) { return .gif }
        if header.starts(with: Data("%PDF".utf8)) { return .pdf }
        if header.count >= 12 {
            let brand = header.subdata(in: 4..<8)
            if brand == Data("ftyp".utf8) {
                return .mpeg4Movie
            }
        }
        if header.starts(with: Data("<!DOC".utf8)) || header.starts(with: Data("<html".utf8)) || header.starts(with: Data("<HTML".utf8)) {
            return .html
        }
        return nil
    }
}

private struct TransferResult: Sendable {
    let fileURL: URL
    let finalURL: URL
    let statusCode: Int
    let mimeType: String?
    let contentDisposition: String?
}

/// Locked mutable state. `@unchecked Sendable` is the session-delegate box: every stored property is touched under `lock`.
private final class TransferDelegate: NSObject, URLSessionTaskDelegate, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double?) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<TransferResult, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var fileURL: URL?
    private var failure: Error?

    init(onProgress: @escaping @Sendable (Double?) -> Void) {
        self.onProgress = onProgress
    }

    func begin(
        session: URLSession,
        url: URL,
        continuation: CheckedContinuation<TransferResult, Error>
    ) {
        let task = session.downloadTask(with: url)
        lock.lock()
        self.session = session
        self.continuation = continuation
        self.task = task
        lock.unlock()
        task.resume()
    }

    func cancel() {
        lock.lock()
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let scheme = request.url?.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else {
            onProgress(nil)
            return
        }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("calc-download-\(UUID().uuidString)")
        do {
            try FileManager.default.copyItem(at: location, to: destination)
            lock.lock()
            fileURL = destination
            lock.unlock()
        } catch {
            lock.lock()
            failure = error
            lock.unlock()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let cont = continuation
        continuation = nil
        let file = fileURL
        let storedFailure = failure
        lock.unlock()
        session.finishTasksAndInvalidate()

        if let error {
            if let file { try? FileManager.default.removeItem(at: file) }
            if (error as? URLError)?.code == .cancelled {
                cont?.resume(throwing: CancellationError())
            } else {
                cont?.resume(throwing: SecurityError.linkDownloadFailed)
            }
            return
        }
        if let storedFailure {
            cont?.resume(throwing: storedFailure)
            return
        }
        guard let file, let response = task.response as? HTTPURLResponse else {
            cont?.resume(throwing: SecurityError.linkDownloadFailed)
            return
        }
        let finalURL = task.currentRequest?.url ?? response.url ?? file
        cont?.resume(returning: TransferResult(
            fileURL: file,
            finalURL: finalURL,
            statusCode: response.statusCode,
            mimeType: response.mimeType,
            contentDisposition: response.value(forHTTPHeaderField: "Content-Disposition")
        ))
    }
}
