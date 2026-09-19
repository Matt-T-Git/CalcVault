import CloudKit
import XCTest
@testable import Calc

final class CloudKitAccountTests: XCTestCase {
    func testCouldNotDetermineDoesNotLookLikeSignedOut() {
        XCTAssertNil(CloudKitAccount.error(for: .available))
        XCTAssertNil(CloudKitAccount.error(for: .couldNotDetermine))
    }

    func testNoAccountAsksToSignIn() {
        guard case .iCloudAccountUnavailable = CloudKitAccount.error(for: .noAccount) else {
            return XCTFail("expected the sign-in error")
        }
    }

    func testRestrictedAndTemporaryStatusesHaveTheirOwnErrors() {
        guard case .iCloudRestricted = CloudKitAccount.error(for: .restricted) else {
            return XCTFail("expected the restricted error")
        }
        guard case .iCloudTemporarilyUnavailable = CloudKitAccount.error(for: .temporarilyUnavailable) else {
            return XCTFail("expected the temporary error")
        }
    }
}
