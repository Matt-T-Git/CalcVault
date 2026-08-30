import CryptoKit
import XCTest
@testable import Calc

final class CryptoEngineTests: XCTestCase {
    func testChunkedRoundTripStreamsWithoutChangingFormat() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = directory.appendingPathComponent("source.bin")
        let encrypted = directory.appendingPathComponent("encrypted.bin")
        let decrypted = directory.appendingPathComponent("decrypted.bin")
        let plaintext = Data(repeating: 0xA5, count: 2_500_000)
        try plaintext.write(to: source)

        let key = SymmetricKey(size: .bits256)
        try await CryptoEngine.shared.encryptLargeFile(at: source, to: encrypted, using: key)
        try await CryptoEngine.shared.decryptLargeFile(at: encrypted, to: decrypted, using: key)

        XCTAssertEqual(try Data(contentsOf: decrypted), plaintext)
    }

    func testStreamingDecryptReadsLegacyChunkContainer() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let encryptedURL = directory.appendingPathComponent("legacy.bin")
        let decryptedURL = directory.appendingPathComponent("decrypted.bin")
        let key = SymmetricKey(size: .bits256)
        let chunks = [
            Data(repeating: 0x11, count: 1_024),
            Data(repeating: 0x22, count: 2_048)
        ]

        var legacy = encodedUInt32(UInt32(chunks.count))
        for chunk in chunks {
            let sealed = try await CryptoEngine.shared.encrypt(chunk, using: key)
            legacy.append(encodedUInt32(UInt32(sealed.count)))
            legacy.append(sealed)
        }
        try legacy.write(to: encryptedURL)

        try await CryptoEngine.shared.decryptLargeFile(
            at: encryptedURL,
            to: decryptedURL,
            using: key
        )

        XCTAssertEqual(try Data(contentsOf: decryptedURL), chunks.reduce(into: Data(), { $0.append($1) }))
    }

    func testTemporaryPlaintextIsRemovedWithItsContainer() async throws {
        let url = try await VaultTemporaryFiles.shared.makeURL(filename: "Report.pdf")
        try Data("secret".utf8).write(to: url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        await VaultTemporaryFiles.shared.remove(url)

        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testFilesImportCopyPreservesNameAndContent() async throws {
        let source = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("txt")
        let content = Data("private note".utf8)
        try content.write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }

        let imported = try await VaultTemporaryFiles.shared.copyImportedFile(from: source)

        XCTAssertEqual(imported.filename, source.lastPathComponent)
        XCTAssertEqual(imported.url.lastPathComponent, source.lastPathComponent)
        XCTAssertEqual(try Data(contentsOf: imported.url), content)
        XCTAssertTrue(imported.contentType.conforms(to: .text))
        await VaultTemporaryFiles.shared.remove(imported.url)
    }

    func testHiddenFlagIsBackwardCompatibleAndRoundTrips() throws {
        var item = VaultItem(
            displayName: "Private",
            mediaType: .image,
            byteSize: 10,
            uti: "public.jpeg",
            isLarge: false,
            folderID: UUID()
        )

        var legacyObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any]
        )
        legacyObject.removeValue(forKey: "isHiddenFromLibrary")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        XCTAssertFalse(try JSONDecoder().decode(VaultItem.self, from: legacyData).isHiddenFromLibrary)

        item.isHiddenFromLibrary = true
        let decoded = try JSONDecoder().decode(
            VaultItem.self,
            from: JSONEncoder().encode(item)
        )
        XCTAssertTrue(decoded.isHiddenFromLibrary)
    }

    private func encodedUInt32(_ value: UInt32) -> Data {
        var bigEndian = value.bigEndian
        return withUnsafeBytes(of: &bigEndian) { Data($0) }
    }
}
