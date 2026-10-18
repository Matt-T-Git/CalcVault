import SwiftUI
import XCTest
@testable import Calc

final class ChromeControlTests: XCTestCase {
    func testControlsStayInListOrderInsideTheirSlot() {
        let manifest = ChromeManifest([
            action(.close, slot: .dismiss),
            action(.brightness, slot: .adjustments),
            action(.volume, slot: .adjustments),
            ChromeControl.airPlay(),
        ])

        XCTAssertEqual(manifest.controls(in: .dismiss).map(\.id), [.close])
        XCTAssertEqual(manifest.controls(in: .adjustments).map(\.id), [.brightness, .volume])
        XCTAssertEqual(manifest.controls(in: .output).map(\.id), [.airPlay])
        XCTAssertTrue(manifest.controls(in: .item).isEmpty)
        XCTAssertTrue(manifest.conflicts.isEmpty)
    }

    func testDuplicateControlsKeepTheFirstAndRecordTheRest() {
        let manifest = ChromeManifest([
            action(.volume, slot: .adjustments, title: "First"),
            action(.volume, slot: .adjustments, title: "Second"),
            action(.brightness, slot: .adjustments, title: "Brightness"),
        ])

        XCTAssertEqual(manifest.controls(in: .adjustments).map(\.title), ["First", "Brightness"])
        XCTAssertEqual(manifest.conflicts, [.volume])
    }

    func testOneOpenPanelPerEdgeDropsTheLaterToggle() {
        let manifest = ChromeManifest([
            toggle(.brightness, leading: true, isOn: true, title: "Brightness"),
            toggle(.volume, leading: true, isOn: true, title: "Volume"),
            toggle(.fitFill, leading: false, isOn: true, title: "Fill"),
        ])

        XCTAssertEqual(manifest.panels[.leading]?.title, "Brightness")
        XCTAssertEqual(manifest.panels[.trailing]?.title, "Fill")
        XCTAssertEqual(manifest.openEdges, [.leading, .trailing])
        XCTAssertEqual(manifest.conflicts, [.volume])
    }

    func testAClosedToggleLeavesItsEdgeFree() {
        let manifest = ChromeManifest([
            toggle(.brightness, leading: true, isOn: false, title: "Brightness"),
            toggle(.volume, leading: true, isOn: true, title: "Volume"),
        ])

        XCTAssertEqual(manifest.panels[.leading]?.title, "Volume")
        XCTAssertTrue(manifest.conflicts.isEmpty)
    }

    func testFoldingKeepsOrderAndLeavesARoutePickerInline() {
        let controls = [
            action(.brightness, slot: .adjustments),
            ChromeControl.airPlay(),
            action(.volume, slot: .adjustments),
            action(.fitFill, slot: .adjustments),
        ]

        let folded = foldChromeControls(controls, capacity: 3)

        XCTAssertEqual(folded.inline.map(\.id), [.brightness, .airPlay])
        XCTAssertEqual(folded.folded.map(\.id), [.volume, .fitFill])
        XCTAssertFalse(ChromeControl.airPlay().canFold)
    }

    func testASingleLeftoverIsNotPutInAMenu() {
        let controls = [
            ChromeControl.airPlay(),
            action(.pictureInPicture, slot: .output),
        ]

        let folded = foldChromeControls(controls, capacity: 1)

        XCTAssertEqual(folded.inline.map(\.id), [.airPlay, .pictureInPicture])
        XCTAssertTrue(folded.folded.isEmpty)
    }

    func testNothingFoldsWhenTheRowHasRoom() {
        let controls = [
            action(.brightness, slot: .adjustments),
            action(.volume, slot: .adjustments),
        ]

        let folded = foldChromeControls(controls, capacity: 2)

        XCTAssertEqual(folded.inline.map(\.id), [.brightness, .volume])
        XCTAssertTrue(folded.folded.isEmpty)
    }

    func testItemPositionIsAbsentForASingleItem() {
        XCTAssertNil(ItemPosition(index: 0, count: 1))
        XCTAssertNil(ItemPosition(index: 0, count: 0))
        XCTAssertNil(ItemPosition(index: 3, count: 3))

        let position = ItemPosition(index: 2, count: 12)
        XCTAssertEqual(position?.index, 2)
        XCTAssertEqual(position?.count, 12)
        XCTAssertEqual(position?.label, "3 of 12")
    }

    private func action(
        _ id: PlaybackControlID,
        slot: ChromeSlot,
        title: String = "Control"
    ) -> ChromeControl {
        ChromeControl.action(id: id, slot: slot, title: title, systemImage: "circle") {}
    }

    private func toggle(
        _ id: PlaybackControlID,
        leading: Bool,
        isOn: Bool,
        title: String
    ) -> ChromeControl {
        ChromeControl.toggle(
            id: id,
            slot: .adjustments,
            title: title,
            systemImage: "circle",
            isOn: isOn,
            accessibilityValue: isOn ? "On" : "Off",
            reveals: LevelPanel(edge: leading ? .leading : .trailing, value: .constant(0.5), icon: "circle")
        ) {}
    }
}
