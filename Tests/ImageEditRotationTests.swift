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

    func testNormalizedCropRatios() {
        let size = CGSize(width: 400, height: 200)
        XCTAssertEqual(AspectPreset.original.normalizedRatio(imageSize: size), 1)
        XCTAssertNil(AspectPreset.free.normalizedRatio(imageSize: size))
        XCTAssertEqual(
            AspectPreset.threeTwo.normalizedRatio(imageSize: size) ?? -1,
            1.5 * 200 / 400,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            AspectPreset.nineSixteen.normalizedRatio(imageSize: size) ?? -1,
            (9.0 / 16.0) * 200 / 400,
            accuracy: 0.0001
        )
    }

    func testClockwiseCropRotation() {
        let rect = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)
        let turned = PhotoEditSession.rotateCrop(rect, clockwise: true)
        XCTAssertEqual(turned.origin.x, 0.4, accuracy: 0.0001)
        XCTAssertEqual(turned.origin.y, 0.1, accuracy: 0.0001)
        XCTAssertEqual(turned.width, 0.4, accuracy: 0.0001)
        XCTAssertEqual(turned.height, 0.3, accuracy: 0.0001)
    }

    func testClockwiseUnitTransform() {
        let turned = CGPoint(x: 0.2, y: 0.4).applying(PhotoEditSession.clockwiseUnitTransform)
        XCTAssertEqual(turned.x, 0.6, accuracy: 0.0001)
        XCTAssertEqual(turned.y, 0.2, accuracy: 0.0001)
    }

    func testFlipTwiceRestoresOrientation() {
        var session = PhotoEditSession()
        session.flipHorizontally()
        session.flipHorizontally()
        XCTAssertFalse(session.flipHorizontal)
        session.flipVertically()
        session.flipVertically()
        XCTAssertFalse(session.flipVertical)
    }

    func testLabelScaleIncreasesFontSizeAndUndoRestoresIt() {
        let size = CGSize(width: 400, height: 300)
        let base = PhotoLabelMetrics.fontSize(text: "Hello", in: size, scale: 1)
        let larger = PhotoLabelMetrics.fontSize(text: "Hello", in: size, scale: 2)
        XCTAssertGreaterThan(larger, base)

        var history = PhotoEditHistory()
        history.session.labels = [PhotoLabel(text: "Hello")]
        history.pushDiscrete()
        history.session.labels[0].scale = 2
        history.undo()
        XCTAssertEqual(history.session.labels[0].scale, 1)
    }

    func testUndoRestoresSessionBeforeLastChange() {
        var history = PhotoEditHistory()
        history.pushDiscrete()
        history.session.straighten = 8
        XCTAssertTrue(history.canUndo)
        history.undo()
        XCTAssertEqual(history.session.straighten, 0)
        XCTAssertFalse(history.canUndo)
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
