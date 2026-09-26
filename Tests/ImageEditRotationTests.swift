import UIKit
import XCTest
@testable import Calc

final class ImageEditRotationTests: XCTestCase {
    func testSecondNinetyDegreeRotateKeepsOriginalScaleAndPixelSize() async {
        let image = solidImage(width: 40, height: 20, scale: 1)

        let once = await image.rotated(by: 90)
        XCTAssertEqual(once.scale, 1)
        XCTAssertEqual(once.pixelWidth, 20)
        XCTAssertEqual(once.pixelHeight, 40)

        let twice = await once.rotated(by: 90)
        XCTAssertEqual(twice.scale, 1)
        XCTAssertEqual(twice.pixelWidth, 40)
        XCTAssertEqual(twice.pixelHeight, 20)
    }

    func testCoalescedOneEightyRotateDoesNotUpscale() async {
        let image = solidImage(width: 32, height: 16, scale: 1)
        let rotated = await image.rotated(by: 180)
        XCTAssertEqual(rotated.scale, image.scale)
        XCTAssertEqual(rotated.pixelWidth, image.pixelWidth)
        XCTAssertEqual(rotated.pixelHeight, image.pixelHeight)
    }

    func testCopyDisplayNameUsesCopyThenNumber() {
        XCTAssertEqual(VaultStore.copyDisplayName(for: "Photo", existing: []), "Photo copy")
        XCTAssertEqual(
            VaultStore.copyDisplayName(for: "Photo", existing: ["Photo copy"]),
            "Photo copy 2"
        )
        XCTAssertEqual(
            VaultStore.copyDisplayName(
                for: "Photo",
                existing: ["Photo copy", "Photo copy 2"]
            ),
            "Photo copy 3"
        )
    }

    private func solidImage(width: Int, height: Int, scale: CGFloat) -> UIImage {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}

private extension UIImage {
    var pixelWidth: Int { cgImage?.width ?? Int(size.width * scale) }
    var pixelHeight: Int { cgImage?.height ?? Int(size.height * scale) }
}
