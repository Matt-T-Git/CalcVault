import XCTest
@testable import Calc

final class TransferFramingTests: XCTestCase {
    func testHeaderRoundTrips() throws {
        for count in [0, 1, 255, 256, 65_535, 1_048_576, TransferFraming.maximumFrameByteSize] {
            let header = try TransferFraming.header(forPayloadCount: count)
            XCTAssertEqual(header.count, TransferFraming.headerByteCount)
            XCTAssertEqual(try TransferFraming.payloadCount(fromHeader: header), count)
        }
    }

    func testFramePrefixesPayloadWithItsLength() throws {
        let payload = Data(repeating: 0x7F, count: 300)
        let frame = try TransferFraming.frame(payload)

        XCTAssertEqual(frame.count, payload.count + TransferFraming.headerByteCount)
        let header = frame.prefix(TransferFraming.headerByteCount)
        XCTAssertEqual(try TransferFraming.payloadCount(fromHeader: Data(header)), payload.count)
        XCTAssertEqual(Data(frame.dropFirst(TransferFraming.headerByteCount)), payload)
    }

    func testRejectsTruncatedHeader() {
        XCTAssertThrowsError(try TransferFraming.payloadCount(fromHeader: Data([0, 0, 1])))
        XCTAssertThrowsError(try TransferFraming.payloadCount(fromHeader: Data()))
    }

    /// A peer claiming an enormous frame must be refused before allocating.
    func testRejectsOversizedFrame() {
        let oversized = UInt32(TransferFraming.maximumFrameByteSize + 1).bigEndian
        let header = withUnsafeBytes(of: oversized) { Data($0) }
        XCTAssertThrowsError(try TransferFraming.payloadCount(fromHeader: header))
        XCTAssertThrowsError(
            try TransferFraming.header(forPayloadCount: TransferFraming.maximumFrameByteSize + 1)
        )
    }

    /// Control-frame helpers must still refuse a gigabyte header so
    /// `receiveFrame()` never allocates it. File streaming parses the same
    /// header with `length(fromHeader:)` and writes it to disk in 64 KB pieces.
    func testRejectsGigabyteScaleControlFrame() {
        var bigEndian = UInt32(1_476_405_609).bigEndian
        let header = withUnsafeBytes(of: &bigEndian) { Data($0) }
        XCTAssertEqual(try TransferFraming.length(fromHeader: header), 1_476_405_609)
        XCTAssertThrowsError(try TransferFraming.payloadCount(fromHeader: header))
    }

    func testFlowControlWindowIsOneMegabyte() {
        XCTAssertEqual(TransferFraming.flowControlWindowByteSize, 1_048_576)
        XCTAssertEqual(TransferMessage.protocolVersion, 2)
    }

    func testFileChunkTag() {
        XCTAssertTrue(TransferMessage.isFileChunk(tag: 4))
        XCTAssertFalse(TransferMessage.isFileChunk(tag: 1))
    }
}

final class TransferMessageTests: XCTestCase {
    private func manifest() -> VaultArchiveManifest {
        VaultArchiveManifest(entries: [
            VaultArchiveEntry(
                vaultKind: .primary,
                role: .blob,
                fileID: UUID(),
                byteSize: 2_048,
                sha256: String(repeating: "a", count: 64)
            )
        ])
    }

    func testStartRoundTrips() throws {
        let original = TransferMessage.Start(
            protocolVersion: TransferMessage.protocolVersion,
            manifest: manifest(),
            vaultKinds: [.primary, .decoy]
        )
        guard case .start(let decoded) = try TransferMessage.decoded(
            from: try TransferMessage.start(original).encoded()
        ) else {
            return XCTFail("Wrong case decoded")
        }
        XCTAssertEqual(decoded.protocolVersion, original.protocolVersion)
        XCTAssertEqual(decoded.vaultKinds, original.vaultKinds)
        XCTAssertEqual(decoded.manifest, original.manifest)
    }

    func testKeyMaterialRoundTripsWithoutAlteringBytes() throws {
        let original = TransferMessage.VaultKeyMaterial(
            vaultKind: .decoy,
            wrapData: Data((0..<64).map { UInt8($0) }),
            saltData: Data((0..<16).map { UInt8($0) }),
            biometricsWereEnabled: true
        )
        guard case .vaultKeyMaterial(let decoded) = try TransferMessage.decoded(
            from: try TransferMessage.vaultKeyMaterial(original).encoded()
        ) else {
            return XCTFail("Wrong case decoded")
        }
        XCTAssertEqual(decoded.wrapData, original.wrapData)
        XCTAssertEqual(decoded.saltData, original.saltData)
        XCTAssertEqual(decoded.vaultKind, .decoy)
        XCTAssertTrue(decoded.biometricsWereEnabled)
    }

    /// Chunks are the hot path, so they must survive without base64 or copies.
    func testChunkRoundTripsAsRawBytes() throws {
        let payload = Data(repeating: 0xC3, count: 1_048_576)
        let encoded = try TransferMessage.fileChunk(payload).encoded()

        XCTAssertEqual(encoded.count, payload.count + 1, "Chunks must not be re-encoded")
        guard case .fileChunk(let decoded) = try TransferMessage.decoded(from: encoded) else {
            return XCTFail("Wrong case decoded")
        }
        XCTAssertEqual(decoded, payload)
    }

    func testAcknowledgeAndCancelRoundTrip() throws {
        let ack = TransferMessage.Acknowledge(stage: .verified, entryID: "primary/blob/x")
        guard case .acknowledge(let decodedAck) = try TransferMessage.decoded(
            from: try TransferMessage.acknowledge(ack).encoded()
        ) else { return XCTFail("Wrong case decoded") }
        XCTAssertEqual(decodedAck.stage, .verified)

        let window = TransferMessage.Acknowledge(stage: .window, entryID: "primary/blob/x")
        guard case .acknowledge(let decodedWindow) = try TransferMessage.decoded(
            from: try TransferMessage.acknowledge(window).encoded()
        ) else { return XCTFail("Wrong case decoded") }
        XCTAssertEqual(decodedWindow.stage, .window)

        let cancel = TransferMessage.Cancel(reason: "stopped")
        guard case .cancel(let decodedCancel) = try TransferMessage.decoded(
            from: try TransferMessage.cancel(cancel).encoded()
        ) else { return XCTFail("Wrong case decoded") }
        XCTAssertEqual(decodedCancel.reason, "stopped")
    }

    func testRejectsUnknownTagAndCorruptBody() {
        XCTAssertThrowsError(try TransferMessage.decoded(from: Data([99, 1, 2, 3])))
        XCTAssertThrowsError(try TransferMessage.decoded(from: Data()))
        // Valid tag, unparseable JSON.
        XCTAssertThrowsError(try TransferMessage.decoded(from: Data([1, 0x7B, 0x7B])))
    }
}
