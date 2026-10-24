import ImageIO
import UIKit
import XCTest
@testable import Calc

final class MediaMetadataWriterTests: XCTestCase {
    func testImageWriterSetsCameraAndLocationThenRemovesLocation() async throws {
        let original = jpegData()
        var draft = MediaMetadataDraft.fromImageData(original)
        draft.showsCameraFields = true
        draft.showsCreditFields = false
        draft.make = "FileSafe"
        draft.model = "Vault Camera"
        draft.software = "Calc"
        draft.lens = "Test Lens"
        draft.userComment = "Private note"
        draft.takenAt = Date(timeIntervalSince1970: 1_700_000_000)
        draft.includeLocation = true
        draft.latitude = 37.7749
        draft.longitude = -122.4194

        let withLocation = try await ImageMetadataWriter.applying(draft, to: original)
        let loaded = MediaMetadataDraft.fromImageData(withLocation)
        XCTAssertEqual(loaded.make, "FileSafe")
        XCTAssertEqual(loaded.model, "Vault Camera")
        XCTAssertEqual(loaded.software, "Calc")
        XCTAssertEqual(loaded.lens, "Test Lens")
        XCTAssertEqual(loaded.userComment, "Private note")
        XCTAssertEqual(loaded.takenAt?.timeIntervalSince1970 ?? 0, draft.takenAt?.timeIntervalSince1970 ?? 1, accuracy: 1)
        XCTAssertTrue(loaded.includeLocation)
        XCTAssertEqual(loaded.latitude ?? 0, 37.7749, accuracy: 0.0001)
        XCTAssertEqual(loaded.longitude ?? 0, -122.4194, accuracy: 0.0001)
        XCTAssertTrue(ImageMetadataReader.sections(from: withLocation).contains { $0.title == String(localized: "Location") })

        draft.includeLocation = false
        let stripped = try await ImageMetadataWriter.applying(draft, to: withLocation)
        let strippedDraft = MediaMetadataDraft.fromImageData(stripped)
        XCTAssertFalse(strippedDraft.includeLocation)
        XCTAssertFalse(ImageMetadataReader.sections(from: stripped).contains { $0.title == String(localized: "Location") })
    }

    func testStrippingCaptureDetailsRemovesLocationCameraAndDates() async throws {
        let original = jpegData()
        var draft = MediaMetadataDraft.fromImageData(original)
        draft.make = "FileSafe"
        draft.model = "Vault Camera"
        draft.lens = "Test Lens"
        draft.software = "Calc"
        draft.userComment = "Keep this"
        draft.takenAt = Date(timeIntervalSince1970: 1_700_000_000)
        draft.includeLocation = true
        draft.latitude = 37.7749
        draft.longitude = -122.4194

        let tagged = try await ImageMetadataWriter.applying(draft, to: original)
        let stripped = try await ImageMetadataWriter.strippingCaptureDetails(from: tagged)
        let loaded = MediaMetadataDraft.fromImageData(stripped)
        XCTAssertFalse(loaded.includeLocation)
        XCTAssertNil(loaded.takenAt)
        XCTAssertEqual(loaded.make, "")
        XCTAssertEqual(loaded.model, "")
        XCTAssertEqual(loaded.lens, "")
        XCTAssertEqual(loaded.software, "")
        XCTAssertEqual(loaded.userComment, "Keep this")
    }

    func testOrientationDescriptionIsReadable() {
        XCTAssertEqual(ImageMetadataReader.orientationDescription(for: 1), String(localized: "Normal"))
        XCTAssertEqual(ImageMetadataReader.orientationDescription(for: 6), String(localized: "Rotated right"))
        XCTAssertEqual(ImageMetadataReader.orientationDescription(for: 8), String(localized: "Rotated left"))
        XCTAssertNil(ImageMetadataReader.orientationDescription(for: 0))
    }

    func testCoordinatePairParsesSignedDecimals() {
        let pair = MediaMetadataDraft.coordinatePair(from: "37.77490, -122.41940")
        XCTAssertEqual(pair?.latitude ?? 0, 37.7749, accuracy: 0.00001)
        XCTAssertEqual(pair?.longitude ?? 0, -122.4194, accuracy: 0.00001)
        XCTAssertEqual(MediaMetadataDraft.parseCoordinate("-0.1278") ?? 0, -0.1278, accuracy: 0.00001)
        XCTAssertNil(MediaMetadataDraft.parseCoordinate("-"))
    }

    func testISO6709RoundTripsCoordinates() {
        let encoded = MediaMetadataDraft.iso6709(latitude: 51.5074, longitude: -0.1278)
        let decoded = MediaMetadataDraft.coordinates(fromISO6709: encoded)
        XCTAssertEqual(decoded?.0 ?? 0, 51.5074, accuracy: 0.0001)
        XCTAssertEqual(decoded?.1 ?? 0, -0.1278, accuracy: 0.0001)
    }

    private func jpegData() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8), format: format).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        guard let data = image.jpegData(compressionQuality: 0.9) else {
            XCTFail("Could not create JPEG")
            return Data()
        }
        return data
    }
}
