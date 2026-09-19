import XCTest
@testable import Calc

final class VaultArchiveTests: XCTestCase {
    private var root: URL!
    private var paths: VaultPaths!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        paths = VaultPaths(kind: .primary, baseURL: root)
        try paths.ensureDirectories()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ bytes: Int, to url: URL) throws {
        try Data(repeating: 0x5A, count: bytes).write(to: url)
    }

    // MARK: - Enumeration

    func testEnumeratesKeyMaterialManifestBlobsAndThumbs() async throws {
        let itemID = UUID()
        try write(10, to: paths.saltFile)
        try write(20, to: paths.wrapFile)
        try write(30, to: paths.manifestFile)
        try write(40, to: paths.blobURL(for: itemID))
        try write(50, to: paths.thumbURL(for: itemID))

        let entries = try await VaultArchiveEnumerator.shared.entries(for: paths)

        XCTAssertEqual(entries.count, 5)
        XCTAssertEqual(Set(entries.map(\.role)), Set(VaultArchiveRole.allCases))
        XCTAssertEqual(entries.first { $0.role == .blob }?.byteSize, 40)
        XCTAssertEqual(entries.first { $0.role == .blob }?.fileID, itemID)
    }

    /// An interrupted import leaves `{uuid}.partial` behind. Those are not
    /// vault data and must never be transferred or uploaded.
    func testSkipsPartialStagingFiles() async throws {
        let itemID = UUID()
        try write(40, to: paths.blobURL(for: itemID))
        try write(15, to: paths.blobs.appendingPathComponent("\(UUID().uuidString).partial"))

        let entries = try await VaultArchiveEnumerator.shared.entries(for: paths)
        XCTAssertEqual(entries.count { $0.role == .blob }, 1)
    }

    func testSkipsFilesThatAreNotItemIdentifiers() async throws {
        try write(12, to: paths.blobs.appendingPathComponent("notes.txt"))
        let entries = try await VaultArchiveEnumerator.shared.entries(for: paths)
        XCTAssertTrue(entries.filter { $0.role == .blob }.isEmpty)
    }

    /// `VaultStore` has no orphan reconciler, so a blob without a manifest
    /// entry is real and must still be carried across.
    func testIncludesOrphanBlobs() async throws {
        try write(40, to: paths.blobURL(for: UUID()))
        try write(40, to: paths.blobURL(for: UUID()))
        let entries = try await VaultArchiveEnumerator.shared.entries(for: paths)
        XCTAssertEqual(entries.count { $0.role == .blob }, 2)
    }

    func testSkippingDigestsLeavesHashesNil() async throws {
        try write(40, to: paths.blobURL(for: UUID()))
        let entries = try await VaultArchiveEnumerator.shared
            .entries(for: paths, computeDigests: false)
        XCTAssertTrue(entries.allSatisfy { $0.sha256 == nil })
    }

    func testWithSHA256PreservesIdentity() {
        let entry = VaultArchiveEntry(
            vaultKind: .primary,
            role: .blob,
            fileID: UUID(),
            byteSize: 40,
            sha256: nil
        )
        let hashed = entry.withSHA256(String(repeating: "ab", count: 32))
        XCTAssertEqual(hashed.id, entry.id)
        XCTAssertEqual(hashed.byteSize, 40)
        XCTAssertEqual(hashed.sha256?.count, 64)
    }

    // MARK: - Manifest

    func testManifestDigestIsOrderIndependent() async throws {
        for _ in 0..<5 { try write(40, to: paths.blobURL(for: UUID())) }
        let entries = try await VaultArchiveEnumerator.shared.entries(for: paths)

        let forward = VaultArchiveManifest(entries: entries)
        let reversed = VaultArchiveManifest(entries: entries.reversed())
        XCTAssertEqual(forward.digest, reversed.digest)
    }

    func testManifestDigestChangesWithContent() async throws {
        let itemID = UUID()
        try write(40, to: paths.blobURL(for: itemID))
        let before = try await VaultArchiveEnumerator.shared.manifest(for: [paths])

        try write(41, to: paths.blobURL(for: itemID))
        let after = try await VaultArchiveEnumerator.shared.manifest(for: [paths])

        XCTAssertNotEqual(before.digest, after.digest)
    }

    func testDiscrepanciesDetectMissingAndAlteredEntries() async throws {
        let keptID = UUID()
        let removedID = UUID()
        try write(40, to: paths.blobURL(for: keptID))
        try write(40, to: paths.blobURL(for: removedID))
        let expected = try await VaultArchiveEnumerator.shared.manifest(for: [paths])

        try FileManager.default.removeItem(at: paths.blobURL(for: removedID))
        try write(99, to: paths.blobURL(for: keptID))
        let actual = try await VaultArchiveEnumerator.shared.manifest(for: [paths])

        let problems = expected.discrepancies(against: actual)
        XCTAssertEqual(problems.count, 2, "Both the missing and the altered blob should be flagged")
    }

    func testIdenticalManifestsReportNoDiscrepancies() async throws {
        try write(40, to: paths.blobURL(for: UUID()))
        let first = try await VaultArchiveEnumerator.shared.manifest(for: [paths])
        let second = try await VaultArchiveEnumerator.shared.manifest(for: [paths])
        XCTAssertTrue(first.discrepancies(against: second).isEmpty)
    }

    /// Key material is handled by its own message and never uploaded, so the
    /// filter both features rely on has to hold.
    func testKeyMaterialIsExcludedFromBackup() {
        XCTAssertFalse(CloudBackupSchema.isBackedUp(.keyWrap))
        XCTAssertFalse(CloudBackupSchema.isBackedUp(.keySalt))
        XCTAssertTrue(CloudBackupSchema.isBackedUp(.blob))
        XCTAssertTrue(CloudBackupSchema.isBackedUp(.thumb))
        XCTAssertTrue(CloudBackupSchema.isBackedUp(.manifest))
    }

    func testDigestMatchesKnownValue() async throws {
        let url = root.appendingPathComponent("known.bin")
        try Data("abc".utf8).write(to: url)
        // SHA-256("abc")
        XCTAssertEqual(
            try CiphertextDigest.hex(ofFileAt: url),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    func testDigestOfEmptyFile() throws {
        let url = root.appendingPathComponent("empty.bin")
        try Data().write(to: url)
        XCTAssertEqual(
            try CiphertextDigest.hex(ofFileAt: url),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
    }

    /// A chunk smaller than the file proves the POSIX reader stitches reads
    /// rather than stopping after the first `read(2)`.
    func testDigestMatchesAcrossChunkBoundaries() throws {
        let url = root.appendingPathComponent("chunked.bin")
        let bytes = Data((0..<20).map { UInt8($0) })
        try bytes.write(to: url)
        XCTAssertEqual(
            try CiphertextDigest.hex(ofFileAt: url, chunkByteSize: 7),
            CiphertextDigest.hex(of: bytes)
        )
    }

    func testDigestOfCompleteProtectedFile() throws {
        let url = root.appendingPathComponent("protected.bin")
        try Data("abc".utf8).write(to: url, options: .completeFileProtection)
        XCTAssertEqual(
            try CiphertextDigest.hex(ofFileAt: url),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    @MainActor
    func testProgressPercentUsesBytesAndIsCompleteWhenVerifying() {
        let status = CloudBackupStatus()
        status.reset(filesTotal: 4, bytesTotal: 200)
        status.phase = .transferring
        XCTAssertTrue(status.isWaitingToShowProgress)
        status.recordProgress(files: 0, bytes: 50)
        XCTAssertFalse(status.isWaitingToShowProgress)
        XCTAssertEqual(status.fractionComplete, 0.25, accuracy: 0.0001)
        XCTAssertEqual(
            status.percentComplete,
            0.25.formatted(.percent.precision(.fractionLength(0)))
        )
        status.phase = .verifying
        XCTAssertEqual(status.fractionComplete, 1)
        XCTAssertFalse(status.isWaitingToShowProgress)
    }

    @MainActor
    func testPreparingShowsAsWaiting() {
        let status = CloudBackupStatus()
        status.phase = .preparing
        XCTAssertTrue(status.isWaitingToShowProgress)
        XCTAssertEqual(status.fractionComplete, 0)
    }

    @MainActor
    func testRemainingDescriptionStaysCoarse() {
        let status = CloudBackupStatus()
        status.reset(filesTotal: 1, bytesTotal: 1_000)
        status.phase = .transferring
        XCTAssertNil(status.remainingDescription(throughputBytesPerSecond: 0))
        XCTAssertEqual(
            status.remainingDescription(throughputBytesPerSecond: 20),
            "About a minute remaining"
        )
        status.recordProgress(files: 0, bytes: 100)
        XCTAssertEqual(
            status.remainingDescription(throughputBytesPerSecond: 10),
            "About 2 minutes remaining"
        )
        XCTAssertEqual(
            status.remainingDescription(throughputBytesPerSecond: 0.25),
            "About an hour remaining"
        )
    }
}

final class BlobPartSplitterTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func roundTrip(byteCount: Int, partByteSize: Int64) async throws {
        let source = directory.appendingPathComponent("source.bin")
        let rebuilt = directory.appendingPathComponent("rebuilt.bin")
        let parts = directory.appendingPathComponent("parts", isDirectory: true)

        var bytes = Data(count: byteCount)
        for index in 0..<byteCount { bytes[index] = UInt8(index % 251) }
        try bytes.write(to: source)

        let partURLs = try await BlobPartSplitter.shared.split(
            fileAt: source,
            into: parts,
            partByteSize: partByteSize
        )
        let expectedParts = Int(
            (Int64(byteCount) + partByteSize - 1) / partByteSize
        )
        XCTAssertEqual(partURLs.count, max(expectedParts, 1))

        try await BlobPartSplitter.shared.join(parts: partURLs, into: rebuilt)
        XCTAssertEqual(try Data(contentsOf: rebuilt), bytes)
    }

    func testSplitAndJoinBelowPartSize() async throws {
        try await roundTrip(byteCount: 1_000, partByteSize: 4_096)
    }

    /// The boundary is where an off-by-one would produce a stray empty part.
    func testSplitAndJoinExactlyOnPartBoundary() async throws {
        try await roundTrip(byteCount: 8_192, partByteSize: 4_096)
    }

    func testSplitAndJoinWithRemainder() async throws {
        try await roundTrip(byteCount: 10_001, partByteSize: 4_096)
    }

    func testPartCountMatchesSchemaCalculation() {
        let limit = CloudBackupSchema.maximumPartByteSize
        XCTAssertEqual(CloudBackupSchema.partCount(forByteSize: 1), 1)
        XCTAssertEqual(CloudBackupSchema.partCount(forByteSize: limit), 1)
        XCTAssertEqual(CloudBackupSchema.partCount(forByteSize: limit + 1), 2)
        XCTAssertEqual(CloudBackupSchema.partCount(forByteSize: limit * 3), 3)
    }
}
