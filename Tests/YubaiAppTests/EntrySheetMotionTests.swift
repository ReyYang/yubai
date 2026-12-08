import XCTest
@testable import YubaiApp

final class EntrySheetMotionTests: XCTestCase {
    @MainActor
    func testSpringUsesTheInitiatingCompletionExactlyOnce() throws {
        let motion = EntrySheetMotion(settled: true)
        motion.updateHeight(300, reduced: false)
        var completions = 0
        motion.close(reduced: false, sealed: true) { completions += 1 }
        let flight = try XCTUnwrap(motion.flight)
        XCTAssertEqual(completions, 0)
        motion.finish(flight) { XCTFail("The generic close cannot replace the initiating action") }
        motion.finish(flight) { XCTFail("The finished flight cannot close again") }
        XCTAssertEqual(completions, 1)
    }

    @MainActor
    func testReduceMotionUsesTheInitiatingCompletionExactlyOnce() async throws {
        let motion = EntrySheetMotion(settled: false)
        motion.updateHeight(300, reduced: false)
        let oldFlight = try XCTUnwrap(motion.flight)
        let completed = expectation(description: "Reduced-motion close completed")
        completed.assertForOverFulfill = true
        var completions = 0
        motion.close(reduced: true, sealed: true) {
            completions += 1
            completed.fulfill()
        }
        motion.close(reduced: true) { XCTFail("The pending close cannot be replaced") }
        motion.finish(oldFlight) { XCTFail("A superseded spring cannot close the sheet") }
        await fulfillment(of: [completed], timeout: 2)
        XCTAssertEqual(completions, 1)
    }

    /// YHU-8 1A: grabbing the drawer mid-slide starts from its live on-screen offset with zero jump,
    /// and subsequent finger motion tracks 1:1 without adding the pre-takeover threshold travel.
    @MainActor
    func testGrabMidDrawerFlightStartsFromCurrentPosition() async throws {
        let motion = EntrySheetMotion(settled: false)
        motion.updateHeight(600, reduced: false)
        XCTAssertNotNil(motion.flight)
        try await Task.sleep(for: .milliseconds(100))
        let positionBefore = motion.position(at: .now)
        XCTAssertGreaterThan(positionBefore, 0)
        XCTAssertLessThan(positionBefore, 600)

        motion.drag(translation: 7) // the 6 pt decision already travelled
        let now = Date.now
        XCTAssertTrue(motion.dragging)
        XCTAssertNil(motion.flight)
        XCTAssertEqual(motion.position(at: now), positionBefore, accuracy: 2, "the drawer must not jump by the pre-takeover travel")

        motion.drag(translation: 17)
        XCTAssertEqual(motion.position(at: .now), positionBefore + 10, accuracy: 2)
    }
}
