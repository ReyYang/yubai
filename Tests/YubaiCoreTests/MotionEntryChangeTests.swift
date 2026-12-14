import Foundation
import XCTest
@testable import YubaiCore

final class MotionEntryChangeTests: XCTestCase {
    func testNewRowsAreSavedAndRemovedActiveRowsAreDeleted() {
        let kept = UUID(), removed = UUID(), restored = UUID(), added = UUID()
        let change = MotionEntryChange(previous: [kept, removed, restored], previousActive: [kept, removed],
                                       currentActive: [kept, restored, added])
        XCTAssertEqual(change.saved, [added], "a restored row already existed, so it is not a new save")
        XCTAssertEqual(change.deleted, [removed])
    }
}
