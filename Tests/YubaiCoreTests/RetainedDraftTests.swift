import XCTest
@testable import YubaiCore

final class RetainedDraftTests: XCTestCase {
    private let kept = Date(timeIntervalSince1970: 1_800_000_000)
    private let tenMinutes: TimeInterval = 10 * 60

    func testReopenedWithinTenMinutesBringsTheDraftBack() {
        let retained = RetainedDraft("午饭 32", at: kept)
        XCTAssertEqual(retained.draft(at: kept, lifetime: tenMinutes), "午饭 32")
        XCTAssertEqual(retained.draft(at: kept.addingTimeInterval(9 * 60 + 59), lifetime: tenMinutes), "午饭 32")
    }

    func testReopenedTenMinutesOrLaterStartsEmpty() {
        let retained = RetainedDraft("午饭 32", at: kept)
        XCTAssertNil(retained.draft(at: kept.addingTimeInterval(tenMinutes), lifetime: tenMinutes))
        XCTAssertNil(retained.draft(at: kept.addingTimeInterval(3_600), lifetime: tenMinutes))
    }

    func testClockMovedBackwardsStartsEmpty() {
        XCTAssertNil(RetainedDraft("午饭 32", at: kept).draft(at: kept.addingTimeInterval(-1), lifetime: tenMinutes))
    }
}
