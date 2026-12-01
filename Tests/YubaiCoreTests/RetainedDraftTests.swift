import XCTest
@testable import YubaiCore

final class RetainedDraftTests: XCTestCase {
    private let kept = ContinuousClock.now
    private let tenMinutes = Duration.seconds(10 * 60)

    func testReopenedWithinTenMinutesBringsTheDraftBack() {
        let retained = RetainedDraft("午饭 32", at: kept)
        XCTAssertEqual(retained.draft(at: kept, lifetime: tenMinutes), "午饭 32")
        XCTAssertEqual(retained.draft(at: kept.advanced(by: .seconds(9 * 60 + 59)), lifetime: tenMinutes), "午饭 32")
    }

    func testReopenedTenMinutesOrLaterStartsEmpty() {
        let retained = RetainedDraft("午饭 32", at: kept)
        XCTAssertNil(retained.draft(at: kept.advanced(by: tenMinutes), lifetime: tenMinutes))
        XCTAssertNil(retained.draft(at: kept.advanced(by: .seconds(3_600)), lifetime: tenMinutes))
    }

    func testAnInstantBeforeItWasKeptStartsEmpty() {
        XCTAssertNil(RetainedDraft("午饭 32", at: kept).draft(at: kept.advanced(by: .seconds(-1)), lifetime: tenMinutes))
    }

    func testDefaultsReadTheMonotonicClockNow() {
        XCTAssertEqual(RetainedDraft("午饭 32").draft(lifetime: tenMinutes), "午饭 32")
    }
}
