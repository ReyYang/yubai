import XCTest
@testable import YubaiCore

/// The value is main-actor isolated. XCTest runs these on the main thread; Linux XCTest cannot
/// discover `@MainActor` test methods, so each body asserts that isolation instead.
final class DeferredLayoutValueTests: XCTestCase {
    func testNoStateWriteOccursInsideTheGeometryCallback() {
        MainActor.assumeIsolated {
            var jobs: [DeferredLayoutValue<Int>.Job] = []
            let value = DeferredLayoutValue<Int>(schedule: { jobs.append($0) })
            var observed: [Int] = []
            value.submit(44) { observed.append($0) }
            XCTAssertTrue(observed.isEmpty)
            XCTAssertEqual(jobs.count, 1)
            jobs.removeFirst()()
            XCTAssertEqual(observed, [44])
        }
    }
    func testLiveTextSizeReflowPublishesOnlyTheLatestMeasurement() {
        MainActor.assumeIsolated {
            var jobs: [DeferredLayoutValue<Int>.Job] = []
            let value = DeferredLayoutValue<Int>(schedule: { jobs.append($0) })
            var observed: [Int] = []
            for height in [44, 64, 120, 72] { value.submit(height) { observed.append($0) } }
            XCTAssertEqual(jobs.count, 1)
            jobs.removeFirst()()
            value.submit(72) { observed.append($0) }
            XCTAssertTrue(jobs.isEmpty)
            XCTAssertEqual(observed, [72])
        }
    }
    func testCancelledSheetCannotPublishIntoItsReplacement() {
        MainActor.assumeIsolated {
            var jobs: [DeferredLayoutValue<Int>.Job] = []
            let value = DeferredLayoutValue<Int>(schedule: { jobs.append($0) })
            var observed: [Int] = []
            value.submit(44) { observed.append($0) }
            value.cancel()
            value.submit(88) { observed.append($0) }
            jobs.removeFirst()()
            XCTAssertTrue(observed.isEmpty)
            jobs.removeFirst()()
            XCTAssertEqual(observed, [88])
        }
    }
    func testReturningToDeliveredSizeCancelsAnIntermediateReflow() {
        MainActor.assumeIsolated {
            var jobs: [DeferredLayoutValue<Int>.Job] = []
            let value = DeferredLayoutValue<Int>(schedule: { jobs.append($0) })
            var observed: [Int] = []
            value.submit(44) { observed.append($0) }; jobs.removeFirst()()
            value.submit(72) { observed.append($0) }
            value.submit(44) { observed.append($0) }; jobs.removeFirst()()
            XCTAssertEqual(observed, [44])
        }
    }
    func testAReentrantObservationWaitsForAnotherTurn() {
        MainActor.assumeIsolated {
            var jobs: [DeferredLayoutValue<Int>.Job] = []
            let value = DeferredLayoutValue<Int>(schedule: { jobs.append($0) })
            var observed: [Int] = []
            value.submit(44) { height in
                observed.append(height)
                value.submit(88) { observed.append($0) }
            }
            jobs.removeFirst()()
            XCTAssertEqual(observed, [44])
            XCTAssertEqual(jobs.count, 1)
            jobs.removeFirst()()
            XCTAssertEqual(observed, [44, 88])
        }
    }
}
