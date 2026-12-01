import XCTest
@testable import YubaiCore

final class EntryDraftRetentionTests: XCTestCase {
    private let left = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func testDraftStaysWithinTenMinutes() {
        XCTAssertTrue(EntryDraftRetention.keepsDraft(backgroundedAt: left, now: left))
        XCTAssertTrue(EntryDraftRetention.keepsDraft(backgroundedAt: left, now: left.addingTimeInterval(9 * 60)))
        XCTAssertTrue(EntryDraftRetention.keepsDraft(backgroundedAt: left, now: left.addingTimeInterval(10 * 60)))
    }

    func testDraftDropsAfterTenMinutes() {
        XCTAssertFalse(EntryDraftRetention.keepsDraft(backgroundedAt: left, now: left.addingTimeInterval(10 * 60 + 1)))
        XCTAssertFalse(EntryDraftRetention.keepsDraft(backgroundedAt: left, now: left.addingTimeInterval(3 * 3600)))
    }

    func testNeverLeftKeepsDraft() {
        XCTAssertTrue(EntryDraftRetention.keepsDraft(backgroundedAt: nil, now: left))
    }
}
