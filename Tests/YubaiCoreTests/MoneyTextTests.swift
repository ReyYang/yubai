import Foundation
import XCTest
@testable import YubaiCore

final class MoneyTextTests: XCTestCase {
    func testGroupsThousandsWithTwoDecimalsAndLeadingMinus() {
        XCTAssertEqual(Money.text(0), "¥0.00")
        XCTAssertEqual(Money.text(1), "¥0.01")
        XCTAssertEqual(Money.text(-1200), "-¥12.00")
        XCTAssertEqual(Money.text(123_456), "¥1,234.56")
        XCTAssertEqual(Money.text(100_000_000), "¥1,000,000.00")
        XCTAssertEqual(Money.text(-98_765_432_10), "-¥98,765,432.10")
        XCTAssertEqual(Money.text(123_456, currency: false), "1,234.56")
        XCTAssertEqual(Money.text(-5, currency: false), "-0.05")
        XCTAssertEqual(Money.text(.min), "-¥92,233,720,368,547,758.08")
        XCTAssertEqual(Money.text(.max, currency: false), "92,233,720,368,547,758.07")
    }

    /// The arithmetic formatter replaced a shared zh_CN `NumberFormatter`; it must print the same text.
    func testMatchesTheFormerZhCNNumberFormatterOutput() {
        func formatter(_ style: NumberFormatter.Style) -> NumberFormatter {
            let f = NumberFormatter(); f.locale = Locale(identifier: "zh_CN")
            f.numberStyle = style; f.currencySymbol = "¥"
            f.minimumFractionDigits = 2; f.maximumFractionDigits = 2; f.roundingMode = .halfUp
            return f
        }
        let currency = formatter(.currency), plain = formatter(.decimal)
        var generator = SystemRandomNumberGenerator()
        let samples: [Int64] = [0, 1, -1, 9, 10, 99, 100, 999, 1_000, 99_999, 100_000, 123_456_789, -100_000, 999_999_999_99]
            + (0..<500).map { _ in Int64.random(in: -9_999_999_999_99...9_999_999_999_99, using: &generator) }
        for cents in samples {
            let number = NSDecimalNumber(decimal: Decimal(cents) / 100)
            XCTAssertEqual(Money.text(cents), currency.string(from: number), "\(cents)")
            XCTAssertEqual(Money.text(cents, currency: false), plain.string(from: number), "\(cents)")
        }
    }

    func testFormatsConcurrentlyWithoutSharedState() {
        let results = UnsafeMutableBufferPointer<String>.allocate(capacity: 2_000)
        results.initialize(repeating: "")
        defer { results.deinitialize(); results.deallocate() }
        nonisolated(unsafe) let output = results
        DispatchQueue.concurrentPerform(iterations: output.count) { index in
            output[index] = Money.text(Int64(index) * 1_001, currency: index.isMultiple(of: 2))
        }
        for index in 0..<results.count {
            XCTAssertEqual(results[index], Money.text(Int64(index) * 1_001, currency: index.isMultiple(of: 2)))
        }
    }
}
