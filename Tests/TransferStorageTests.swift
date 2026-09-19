import XCTest
@testable import Calc

final class TransferStorageTests: XCTestCase {
    func testRequiredBytesAddsTenPercentHeadroom() {
        XCTAssertEqual(TransferStorage.requiredBytes(forPayload: 100), 110)
        XCTAssertEqual(TransferStorage.requiredBytes(forPayload: 0), 0)
    }

    func testBytesToFreeIsTheShortfall() {
        XCTAssertEqual(TransferStorage.bytesToFree(payload: 100, available: 50), 60)
        XCTAssertNil(TransferStorage.bytesToFree(payload: 100, available: 110))
        XCTAssertNil(TransferStorage.bytesToFree(payload: 100, available: 200))
    }
}
