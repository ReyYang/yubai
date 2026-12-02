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

    /// M42: grabbing the sheet mid-reveal moves nothing on the takeover frame — the reveal edge, the content's
    /// position and its opacity carry on from where they were drawn — and from then on only the finger's own travel
    /// moves the sheet (the travel before the takeover is not added).
    @MainActor
    func testGrabMidRevealStartsFromWhatIsDrawn() async throws {
        let motion = EntrySheetMotion(settled: false, reveals: true)
        motion.updateHeight(600, reduced: false)
        XCTAssertTrue(motion.revealing)
        try await Task.sleep(for: .milliseconds(120))
        let before = Date.now
        let edgeBefore = motion.revealOffset(at: before)
        let opacityBefore = motion.contentOpacity(at: before)
        XCTAssertGreaterThan(edgeBefore, 0)
        XCTAssertLessThan(opacityBefore, 1)

        motion.drag(translation: 7) // the 6 pt decision already travelled
        let now = Date.now
        XCTAssertFalse(motion.revealing)
        XCTAssertEqual(motion.position(at: now), 0, accuracy: 0.001, "the sheet must not jump by the pre-takeover travel")
        XCTAssertEqual(motion.revealOffset(at: now), edgeBefore, accuracy: 2, "the reveal edge holds where it was drawn")
        XCTAssertEqual(motion.contentOpacity(at: now), opacityBefore, accuracy: 0.08, "the content keeps its opacity, then finishes with snappy")

        motion.drag(translation: 17)
        XCTAssertEqual(motion.position(at: .now), 10, accuracy: 0.001)
        XCTAssertEqual(motion.revealOffset(at: .now), edgeBefore, accuracy: 2)
    }
}
