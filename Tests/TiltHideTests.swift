import UIKit
import XCTest
@testable import Calc

final class TiltHideTests: XCTestCase {
    func testUprightGravityLeavesTheScreenUncovered() {
        let coverage = TiltHideMath.coverage(sidewaysGravity: 0)
        XCTAssertEqual(coverage.progress, 0)
    }

    func testRightTiltEntersFromTheLeadingEdge() {
        let coverage = TiltHideMath.coverage(sidewaysGravity: 0.5)
        XCTAssertEqual(coverage.edge, .leading)
        XCTAssertEqual(coverage.progress, 1, accuracy: 0.001)
        XCTAssertTrue(coverage.isFullyCovered)
    }

    func testLeftTiltEntersFromTheTrailingEdge() {
        let coverage = TiltHideMath.coverage(sidewaysGravity: -0.5)
        XCTAssertEqual(coverage.edge, .trailing)
        XCTAssertEqual(coverage.progress, 1, accuracy: 0.001)
        XCTAssertTrue(coverage.isFullyCovered)
    }

    func testTiltBelowTheTriggerStaysUncovered() {
        let coverage = TiltHideMath.coverage(sidewaysGravity: 0.2)
        XCTAssertEqual(coverage.progress, 0)
    }

    func testCoverStaysOnUntilThePhoneReturnsUpright() {
        let held = TiltHideMath.coverage(
            sidewaysGravity: 0.2,
            currentlyCovered: true,
            currentEdge: .trailing
        )
        XCTAssertEqual(held.progress, 1, accuracy: 0.001)
        XCTAssertEqual(held.edge, .trailing)

        let released = TiltHideMath.coverage(
            sidewaysGravity: 0.05,
            currentlyCovered: true,
            currentEdge: .trailing
        )
        XCTAssertEqual(released.progress, 0)
        XCTAssertEqual(released.edge, .trailing)
    }

    func testReturnOvershootKeepsTheOriginalEdge() {
        var track = TiltHideTrack()
        let engaged = TiltHideMath.step(sidewaysGravity: 0.5, track: track)
        track = engaged.track
        XCTAssertEqual(engaged.coverage.edge, .leading)
        XCTAssertTrue(engaged.coverage.isFullyCovered)

        let released = TiltHideMath.step(sidewaysGravity: 0.05, track: track)
        track = released.track
        XCTAssertEqual(released.coverage.progress, 0)
        XCTAssertEqual(released.coverage.edge, .leading)
        XCTAssertTrue(track.needsSettle)

        let overshoot = TiltHideMath.step(sidewaysGravity: -0.6, track: track)
        track = overshoot.track
        XCTAssertEqual(overshoot.coverage.progress, 0)
        XCTAssertEqual(overshoot.coverage.edge, .leading)

        let settled = TiltHideMath.step(sidewaysGravity: 0, track: track)
        track = settled.track
        XCTAssertFalse(track.needsSettle)

        let otherWay = TiltHideMath.step(sidewaysGravity: -0.6, track: track)
        XCTAssertTrue(otherWay.coverage.isFullyCovered)
        XCTAssertEqual(otherWay.coverage.edge, .trailing)
    }

    func testStrongTiltFullyCovers() {
        let coverage = TiltHideMath.coverage(sidewaysGravity: 0.95)
        XCTAssertEqual(coverage.progress, 1, accuracy: 0.001)
        XCTAssertEqual(coverage.edge, .leading)
        XCTAssertTrue(coverage.isFullyCovered)
    }

    func testMissingTiltHideKeysStayOff() throws {
        XCTAssertFalse(VaultConfig.default.tiltHideEnabled)
        XCTAssertEqual(VaultConfig.default.tiltHideStyle, .gradientBlur)

        var object = try XCTUnwrap(
            try PropertyListSerialization.propertyList(
                from: PropertyListEncoder().encode(VaultConfig.default),
                options: [],
                format: nil
            ) as? [String: Any]
        )
        object.removeValue(forKey: "tiltHideEnabled")
        object.removeValue(forKey: "tiltHideStyle")
        let legacy = try PropertyListSerialization.data(
            fromPropertyList: object,
            format: .xml,
            options: 0
        )
        let decoded = try PropertyListDecoder().decode(VaultConfig.self, from: legacy)
        XCTAssertFalse(decoded.tiltHideEnabled)
        XCTAssertEqual(decoded.tiltHideStyle, .gradientBlur)

        var enabled = VaultConfig.default
        enabled.tiltHideEnabled = true
        enabled.tiltHideStyle = .black
        let roundTrip = try PropertyListDecoder().decode(
            VaultConfig.self,
            from: PropertyListEncoder().encode(enabled)
        )
        XCTAssertTrue(roundTrip.tiltHideEnabled)
        XCTAssertEqual(roundTrip.tiltHideStyle, .black)
    }

    func testLandscapeLeftTreatsDeviceUpAsSideways() {
        let sideways = TiltHideMath.interfaceSideways(
            gravityX: 0,
            gravityY: -0.9,
            orientation: .landscapeLeft
        )
        XCTAssertEqual(sideways, 0.9, accuracy: 0.001)
        XCTAssertEqual(TiltHideMath.coverage(sidewaysGravity: sideways).edge, .leading)
    }
}
