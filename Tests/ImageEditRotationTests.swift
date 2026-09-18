import UIKit
import XCTest
@testable import Calc

final class ImageEditRotationTests: XCTestCase {
    func testSecondNinetyDegreeRotateKeepsOriginalScaleAndPixelSize() async {
        let image = solidImage(width: 40, height: 20, scale: 1)

        let once = await image.rotated(by: 90)
        XCTAssertEqual(once.scale, 1)
        XCTAssertEqual(once.size.width, 20)
        XCTAssertEqual(once.size.height, 40)
        XCTAssertEqual(once.pixelSize, CGSize(width: 20, height: 40))

        let twice = await once.rotated(by: 90)
        XCTAssertEqual(twice.scale, 1)
        XCTAssertEqual(twice.size.width, 40)
        XCTAssertEqual(twice.size.height, 20)
        XCTAssertEqual(twice.pixelSize, image.pixelSize)
    }

    func testCoalescedOneEightyRotateDoesNotUpscale() async {
        let image = solidImage(width: 32, height: 16, scale: 1)
        let rotated = await image.rotated(by: 180)
        XCTAssertEqual(rotated.scale, image.scale)
        XCTAssertEqual(rotated.pixelSize, image.pixelSize)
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
    var pixelSize: CGSize {
        CGSize(width: size.width * scale, height: size.height * scale)
    }
}
