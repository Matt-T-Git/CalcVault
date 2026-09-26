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

    func testMultipleTemporaryPlaintextFilesAreRemovedAfterSharing() async throws {
        let urls = try await [
            VaultTemporaryFiles.shared.makeURL(filename: "First.jpg"),
            VaultTemporaryFiles.shared.makeURL(filename: "Second.mov")
        ]
        for url in urls {
            try Data("secret".utf8).write(to: url)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }

        await VaultTempExport.removeTempFiles(urls)

        for url in urls {
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        }
    }

    func testBatchVaultMutationsValidateBeforePersistingAndDeleteFiles() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let paths = VaultPaths(kind: .decoy, baseURL: directory)
        let keychain = KeychainStore(service: "com.filesafe.calc.tests.\(UUID().uuidString)")
        let session = VaultCryptoSession(
            kind: .decoy,
            paths: paths,
            rateLimitPaths: paths,
            keychain: keychain
        )
        _ = try await session.setup(password: "24682468", enableBiometrics: false)
        let store = VaultStore(session: session, paths: paths)
        let folder = VaultFolder(name: "Selected")
        let first = testVaultItem(name: "First", folderID: folder.id)
        let second = testVaultItem(name: "Second")
        let third = testVaultItem(name: "Third")
        try await session.persistManifest(
            VaultManifest(items: [first, second, third], folders: [folder])
        )

        for item in [first, second, third] {
            try VaultPaths.writeProtected(Data("blob".utf8), to: paths.blobURL(for: item.id))
            try VaultPaths.writeProtected(Data("thumb".utf8), to: paths.thumbURL(for: item.id))
        }

        try await store.setFavorite(ids: [first.id, second.id], true)
        var items = try await store.listItems()
        XCTAssertTrue(items.first(where: { $0.id == first.id })?.isFavorite == true)
        XCTAssertTrue(items.first(where: { $0.id == second.id })?.isFavorite == true)
        XCTAssertFalse(items.first(where: { $0.id == third.id })?.isFavorite == true)

        do {
            try await store.setHiddenFromLibrary(ids: [first.id, second.id], true)
            XCTFail("A mixed filed/unfiled selection should be rejected before persisting.")
        } catch {
            // Expected: the whole batch remains unchanged.
        }
        items = try await store.listItems()
        XCTAssertTrue(items.allSatisfy { !$0.isHiddenFromLibrary })

        try await store.moveItems(ids: [first.id, second.id], folderID: folder.id)
        try await store.setHiddenFromLibrary(ids: [first.id, second.id], true)
        items = try await store.listItems()
        XCTAssertTrue(
            items
                .filter { [first.id, second.id].contains($0.id) }
                .allSatisfy { $0.folderID == folder.id && $0.isHiddenFromLibrary }
        )

        try await store.deleteItems([first.id, second.id])
        items = try await store.listItems()
        XCTAssertEqual(items.map(\.id), [third.id])
        for deleted in [first, second] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: paths.blobURL(for: deleted.id).path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: paths.thumbURL(for: deleted.id).path))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.blobURL(for: third.id).path))
        try await keychain.deleteLockoutState()
    }

    func testMixedSelectionCapabilitiesOnlyExposeValidBulkActions() {
        let folderID = UUID()
        let photo = VaultItem(
            displayName: "Photo",
            mediaType: .image,
            byteSize: 1,
            uti: "public.jpeg",
            isLarge: false,
            isFavorite: true,
            folderID: folderID
        )
        let video = VaultItem(
            displayName: "Video",
            mediaType: .video,
            byteSize: 1,
            uti: "public.movie",
            isLarge: false,
            folderID: folderID
        )
        let file = VaultItem(
            displayName: "File",
            mediaType: .file,
            byteSize: 1,
            uti: "public.data",
            isLarge: false
        )
        let audio = VaultItem(
            displayName: "Track",
            mediaType: .audio,
            byteSize: 1,
            uti: "public.mp3",
            isLarge: false,
            folderID: folderID
        )

        let media = VaultSelectionCapabilities(items: [photo, video])
        XCTAssertTrue(media.supportsPhotos)
        XCTAssertTrue(media.canHide)
        XCTAssertTrue(media.sharesFolder)
        XCTAssertEqual(media.commonFolderID, folderID)
        XCTAssertFalse(media.allFavourite)

        let mixed = VaultSelectionCapabilities(items: [photo, file])
        XCTAssertFalse(mixed.supportsPhotos)
        XCTAssertFalse(mixed.canHide)
        XCTAssertFalse(mixed.sharesFolder)
        XCTAssertNil(mixed.commonFolderID)

        let withAudio = VaultSelectionCapabilities(items: [photo, audio])
        XCTAssertFalse(withAudio.supportsPhotos)
        XCTAssertTrue(withAudio.canHide)
        XCTAssertTrue(withAudio.canBlurThumbnail)
        XCTAssertFalse(withAudio.allEligibleThumbnailsBlurred)

        var blurredPhoto = photo
        blurredPhoto.isThumbnailBlurred = true
        let blurredWithAudio = VaultSelectionCapabilities(items: [blurredPhoto, audio])
        XCTAssertTrue(blurredWithAudio.allEligibleThumbnailsBlurred)

        XCTAssertFalse(VaultSelectionCapabilities(items: [audio]).canBlurThumbnail)
    }

    @MainActor
    func testAllMediaFilterIncludesEveryTypeInAFolder() {
        let folderID = UUID()
        let photo = VaultItem(
            displayName: "Photo",
            mediaType: .image,
            byteSize: 1,
            uti: "public.jpeg",
            isLarge: false,
            folderID: folderID
        )
        let video = VaultItem(
            displayName: "Video",
            mediaType: .video,
            byteSize: 1,
            uti: "public.movie",
            isLarge: false,
            folderID: folderID
        )
        let file = VaultItem(
            displayName: "File",
            mediaType: .file,
            byteSize: 1,
            uti: "public.data",
            isLarge: false,
            folderID: folderID
        )
        let audio = VaultItem(
            displayName: "Track",
            mediaType: .audio,
            byteSize: 1,
            uti: "public.mp3",
            isLarge: false,
            folderID: folderID
        )
        let elsewhere = VaultItem(
            displayName: "Other",
            mediaType: .image,
            byteSize: 1,
            uti: "public.jpeg",
            isLarge: false
        )

        let model = VaultViewModel()
        model.items = [photo, video, file, audio, elsewhere]
        model.libraryFilter = .folder(folderID)

        XCTAssertEqual(
            Set(model.displayedItems(mediaType: nil).map(\.id)),
            Set([photo.id, video.id, file.id, audio.id])
        )
        XCTAssertEqual(model.displayedItems(mediaType: .image).map(\.id), [photo.id])
        XCTAssertEqual(model.displayedItems(mediaType: .video).map(\.id), [video.id])
        XCTAssertEqual(model.displayedItems(mediaType: .audio).map(\.id), [audio.id])
        XCTAssertEqual(model.displayedItems(mediaType: .file).map(\.id), [file.id])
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
        legacyObject.removeValue(forKey: "isThumbnailBlurred")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let legacy = try JSONDecoder().decode(VaultItem.self, from: legacyData)
        XCTAssertFalse(legacy.isHiddenFromLibrary)
        XCTAssertFalse(legacy.isThumbnailBlurred)

        item.isHiddenFromLibrary = true
        item.isThumbnailBlurred = true
        let decoded = try JSONDecoder().decode(
            VaultItem.self,
            from: JSONEncoder().encode(item)
        )
        XCTAssertTrue(decoded.isHiddenFromLibrary)
        XCTAssertTrue(decoded.isThumbnailBlurred)
    }

    func testCameraStyleImportDoesNotAttachAPhotosIdentifier() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let paths = VaultPaths(kind: .decoy, baseURL: directory)
        let keychain = KeychainStore(service: "com.filesafe.calc.tests.\(UUID().uuidString)")
        let session = VaultCryptoSession(
            kind: .decoy,
            paths: paths,
            rateLimitPaths: paths,
            keychain: keychain
        )
        _ = try await session.setup(password: "24682468", enableBiometrics: false)
        let store = VaultStore(session: session, paths: paths)

        let capture = try await VaultTemporaryFiles.shared.makeURL(filename: "Photo.jpg")
        try Data(repeating: 0xFF, count: 256).write(to: capture)

        let item = try await store.importFile(
            from: capture,
            displayName: "Photo",
            uti: .jpeg,
            sourceLocalIdentifier: nil
        )
        await VaultTemporaryFiles.shared.remove(capture)

        XCTAssertEqual(item.mediaType, .image)
        XCTAssertNil(item.sourceLocalIdentifier)
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.blobURL(for: item.id).path))
        try await keychain.deleteLockoutState()
    }

    func testConcurrentImportsPersistEveryItem() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let paths = VaultPaths(kind: .decoy, baseURL: directory)
        let keychain = KeychainStore(service: "com.filesafe.calc.tests.\(UUID().uuidString)")
        let session = VaultCryptoSession(
            kind: .decoy,
            paths: paths,
            rateLimitPaths: paths,
            keychain: keychain
        )
        _ = try await session.setup(password: "24682468", enableBiometrics: false)
        let store = VaultStore(session: session, paths: paths)

        let count = 8
        var sources: [URL] = []
        for index in 0..<count {
            let url = try await VaultTemporaryFiles.shared.makeURL(filename: "Photo-\(index).jpg")
            try Data(repeating: UInt8(index), count: 512).write(to: url)
            sources.append(url)
        }
        try await withThrowingTaskGroup(of: VaultItem.self) { group in
            for (index, url) in sources.enumerated() {
                group.addTask {
                    try await store.importFile(
                        from: url,
                        displayName: "Photo \(index)",
                        uti: .jpeg,
                        sourceLocalIdentifier: nil
                    )
                }
            }
            for try await _ in group {}
        }

        let items = try await store.listItems()
        XCTAssertEqual(items.count, count)
        XCTAssertEqual(Set(items.map(\.displayName)).count, count)
        for url in sources {
            await VaultTemporaryFiles.shared.remove(url)
        }
        try await keychain.deleteLockoutState()
    }

    func testConcurrentMetadataMutationsDoNotOverwriteEachOther() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let paths = VaultPaths(kind: .decoy, baseURL: directory)
        let keychain = KeychainStore(service: "com.filesafe.calc.tests.\(UUID().uuidString)")
        let session = VaultCryptoSession(
            kind: .decoy,
            paths: paths,
            rateLimitPaths: paths,
            keychain: keychain
        )
        _ = try await session.setup(password: "24682468", enableBiometrics: false)
        let store = VaultStore(session: session, paths: paths)

        let firstSource = try await VaultTemporaryFiles.shared.makeURL(filename: "First.jpg")
        let secondSource = try await VaultTemporaryFiles.shared.makeURL(filename: "Second.jpg")
        try Data(repeating: 0x11, count: 128).write(to: firstSource)
        try Data(repeating: 0x22, count: 128).write(to: secondSource)
        let first = try await store.importFile(
            from: firstSource,
            displayName: "First",
            uti: .jpeg,
            sourceLocalIdentifier: nil
        )
        let second = try await store.importFile(
            from: secondSource,
            displayName: "Second",
            uti: .jpeg,
            sourceLocalIdentifier: nil
        )

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await store.renameItem(id: first.id, displayName: "Renamed") }
            group.addTask { try await store.setFavorite(id: second.id, true) }
            group.addTask { _ = try await store.createFolder(name: "Concurrent Folder") }
            try await group.waitForAll()
        }

        let items = try await store.listItems()
        let folders = try await store.listFolders()
        XCTAssertEqual(items.first(where: { $0.id == first.id })?.displayName, "Renamed")
        XCTAssertTrue(items.first(where: { $0.id == second.id })?.isFavorite == true)
        XCTAssertTrue(folders.contains { $0.name == "Concurrent Folder" })

        await VaultTemporaryFiles.shared.remove(firstSource)
        await VaultTemporaryFiles.shared.remove(secondSource)
        try await keychain.deleteLockoutState()
    }

    func testSessionRejectsShortSetupCode() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let paths = VaultPaths(kind: .decoy, baseURL: directory)
        let keychain = KeychainStore(service: "com.filesafe.calc.tests.\(UUID().uuidString)")
        let session = VaultCryptoSession(
            kind: .decoy,
            paths: paths,
            rateLimitPaths: paths,
            keychain: keychain
        )

        do {
            _ = try await session.setup(password: "1234567", enableBiometrics: false)
            XCTFail("Expected a short code to be rejected")
        } catch let error as SecurityError {
            guard case .passwordTooShort = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testLegacyLockoutMigratesToKeychain() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let paths = VaultPaths(kind: .decoy, baseURL: directory)
        var legacyConfig = VaultConfig.default
        legacyConfig.failedAttempts = 5
        legacyConfig.lockoutUntil = Date().addingTimeInterval(60)
        try legacyConfig.save(to: paths)

        let keychain = KeychainStore(service: "com.filesafe.calc.tests.\(UUID().uuidString)")
        let session = VaultCryptoSession(
            kind: .decoy,
            paths: paths,
            rateLimitPaths: paths,
            keychain: keychain
        )

        do {
            try await session.unlock(password: "12345678")
            XCTFail("Expected migrated lockout to block unlock")
        } catch let error as SecurityError {
            guard case .rateLimited = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        let migrated = try await keychain.loadLockoutState()
        XCTAssertEqual(migrated?.failedAttempts, 5)
        XCTAssertNotNil(migrated?.lockoutUntil)
        let scrubbedConfig = VaultConfig.load(from: paths)
        XCTAssertEqual(scrubbedConfig.failedAttempts, 0)
        XCTAssertNil(scrubbedConfig.lockoutUntil)
        try await keychain.deleteLockoutState()
    }

    func testManagedTemporaryFileIsRemovedByGlobalCleanup() async throws {
        let url = try await VaultTemporaryFiles.shared.makeURL(filename: "secret.txt")
        try Data("sensitive".utf8).write(to: url, options: .completeFileProtection)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        await VaultTemporaryFiles.shared.removeAll()

        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    private func encodedUInt32(_ value: UInt32) -> Data {
        var bigEndian = value.bigEndian
        return withUnsafeBytes(of: &bigEndian) { Data($0) }
    }

    private func testVaultItem(name: String, folderID: UUID? = nil) -> VaultItem {
        VaultItem(
            displayName: name,
            mediaType: .image,
            byteSize: 4,
            uti: "public.jpeg",
            isLarge: false,
            folderID: folderID
        )
    }
}
