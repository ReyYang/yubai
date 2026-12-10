import XCTest
@testable import YubaiCore

/// Every month calendar (记一笔 / 选周期 popovers, 固定收支) draws these weeks: Sunday first, seven cells each (YHU-13).
final class MonthGridTests: XCTestCase {
    private func weeks(_ text: String) -> [[Int?]] { MonthGrid.weeks(of: Dates.parse(text)!) }

    func testSundayFirstHeader() {
        XCTAssertEqual(MonthGrid.weekdaySymbols, ["日", "一", "二", "三", "四", "五", "六"])
    }

    func testDecember2026StartsTuesdayAndEndsThursday() {
        let grid = weeks("2026-12-15")
        XCTAssertEqual(grid.count, 5)
        XCTAssertTrue(grid.allSatisfy { $0.count == 7 })
        XCTAssertEqual(grid[0], [nil, nil, 1, 2, 3, 4, 5])
        XCTAssertEqual(grid[4], [27, 28, 29, 30, 31, nil, nil])
        XCTAssertEqual(grid.joined().compactMap { $0 }, Array(1...31))
    }

    func testFebruary2026FillsFourWholeWeeks() {
        let grid = weeks("2026-02-01")
        XCTAssertEqual(grid.count, 4)
        XCTAssertEqual(grid[0], [1, 2, 3, 4, 5, 6, 7])
        XCTAssertFalse(grid.joined().contains(nil))
    }

    func testAugust2026StartsSaturdayAndTakesSixWeeks() {
        let grid = weeks("2026-08-31")
        XCTAssertEqual(grid.count, 6)
        XCTAssertEqual(grid[0], [nil, nil, nil, nil, nil, nil, 1])
        XCTAssertEqual(grid[5], [30, 31, nil, nil, nil, nil, nil])
    }
}
