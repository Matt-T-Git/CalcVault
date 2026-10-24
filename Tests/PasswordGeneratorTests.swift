import XCTest
@testable import Calc

final class PasswordGeneratorTests: XCTestCase {
    func testGenerateIncludesEachSelectedClassAndHonorsLength() throws {
        var options = PasswordGenerator.Options()
        options.length = 20
        let password = try PasswordGenerator.generate(options)
        XCTAssertEqual(password.count, 20)
        XCTAssertTrue(password.contains { $0.isUppercase && $0.isLetter })
        XCTAssertTrue(password.contains { $0.isLowercase && $0.isLetter })
        XCTAssertTrue(password.contains { $0.isNumber })
        XCTAssertTrue(password.contains { "!@#$%^&*_-+=?".contains($0) })
    }

    func testGenerateRejectsAnEmptyCharacterSet() {
        var options = PasswordGenerator.Options()
        options.includesUppercase = false
        options.includesLowercase = false
        options.includesNumbers = false
        options.includesSymbols = false
        XCTAssertThrowsError(try PasswordGenerator.generate(options)) { error in
            guard case SecurityError.passwordOptionsEmpty = error else {
                return XCTFail("Expected empty character set, got \(error)")
            }
        }
    }
}

final class RemoteFileDownloaderTests: XCTestCase {
    func testValidatedURLAcceptsHTTPAndRejectsOtherSchemes() throws {
        let https = try RemoteFileDownloader.validatedURL(from: " https://example.com/cat.jpg ")
        XCTAssertEqual(https.scheme, "https")
        XCTAssertThrowsError(try RemoteFileDownloader.validatedURL(from: "file:///tmp/cat.jpg"))
        XCTAssertThrowsError(try RemoteFileDownloader.validatedURL(from: "javascript:alert(1)"))
        XCTAssertThrowsError(try RemoteFileDownloader.validatedURL(from: "not a url"))
    }

    func testFilenamePrefersContentDisposition() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/ignored.bin"))
        let quoted = RemoteFileDownloader.filename(
            from: "attachment; filename=\"cat.jpg\"",
            url: url
        )
        XCTAssertEqual(quoted, "cat.jpg")
        let encoded = RemoteFileDownloader.filename(
            from: "attachment; filename*=UTF-8''photo%20one.png",
            url: url
        )
        XCTAssertEqual(encoded, "photo one.png")
    }

    func testDetectedTypeUsesTheFileExtensionWhenTheMimeIsGeneric() {
        let type = RemoteFileDownloader.detectedType(
            mime: "application/octet-stream",
            filename: "clip.mp4",
            header: Data()
        )
        XCTAssertTrue(type.conforms(to: .movie) || type.conforms(to: .video) || type.conforms(to: .mpeg4Movie))
    }
}
