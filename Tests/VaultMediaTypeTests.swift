import UniformTypeIdentifiers
import XCTest
@testable import Calc

final class VaultMediaTypeTests: XCTestCase {
    func testUTIMappingClassifiesAudioBeforeTheFileFallback() {
        XCTAssertEqual(UTType.mp3.vaultMediaType, .audio)
        XCTAssertEqual(UTType.mpeg4Audio.vaultMediaType, .audio)
        XCTAssertEqual(UTType.wav.vaultMediaType, .audio)
        XCTAssertEqual(UTType.aiff.vaultMediaType, .audio)
        XCTAssertEqual(UTType.jpeg.vaultMediaType, .image)
        XCTAssertEqual(UTType.mpeg4Movie.vaultMediaType, .video)
        XCTAssertEqual(UTType.pdf.vaultMediaType, .file)
    }

    func testMoviesStayVideoEvenWhenTheyAlsoCarryAudio() {
        XCTAssertEqual(UTType.quickTimeMovie.vaultMediaType, .video)
        XCTAssertNotEqual(UTType.mpeg4Movie.vaultMediaType, .audio)
    }

    func testPhotosSupportIsImageAndVideoOnly() {
        XCTAssertTrue(VaultMediaType.image.supportsPhotos)
        XCTAssertTrue(VaultMediaType.video.supportsPhotos)
        XCTAssertFalse(VaultMediaType.audio.supportsPhotos)
        XCTAssertFalse(VaultMediaType.file.supportsPhotos)
        XCTAssertFalse(VaultMediaType.password.supportsPhotos)
    }

    func testManifestMigrationPromotesFileAudioByUTI() {
        var manifest = VaultManifest(items: [
            VaultItem(
                displayName: "Song",
                mediaType: .file,
                byteSize: 12,
                uti: "public.mp3",
                isLarge: false
            ),
            VaultItem(
                displayName: "Notes",
                mediaType: .file,
                byteSize: 4,
                uti: "public.plain-text",
                isLarge: false
            ),
        ])

        XCTAssertTrue(manifest.migrateLegacyAudioItems())
        XCTAssertEqual(manifest.items[0].mediaType, .audio)
        XCTAssertEqual(manifest.items[1].mediaType, .file)
        XCTAssertFalse(manifest.migrateLegacyAudioItems())
    }

    func testListItemsPersistsMigratedAudioType() async throws {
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

        var manifest = try await session.loadManifest()
        manifest.items.append(
            VaultItem(
                displayName: "Legacy Track",
                mediaType: .file,
                byteSize: 8,
                uti: "public.mp3",
                isLarge: false
            )
        )
        try await session.persistManifest(manifest)

        let listed = try await store.listItems()
        XCTAssertEqual(listed.first?.mediaType, .audio)

        let reloaded = try await session.loadManifest()
        XCTAssertEqual(reloaded.items.first?.mediaType, .audio)
        try await keychain.deleteLockoutState()
    }
}
