import XCTest
@testable import YubaiCore

final class BillSpeechTests: XCTestCase {
    func testWholeYuanDropTheCents() {
        XCTAssertEqual(BillSpeech.amount(3_200, .expense), "支出 32 元")
        XCTAssertEqual(BillSpeech.amount(3_200, .income), "收入 32 元")
        XCTAssertEqual(BillSpeech.amount(3_200, .transfer), "转账 32 元")
        XCTAssertEqual(BillSpeech.amount(0, .expense), "支出 0 元")
    }

    func testCentsKeepTwoDigits() {
        XCTAssertEqual(BillSpeech.amount(3_250, .expense), "支出 32.50 元")
        XCTAssertEqual(BillSpeech.amount(3_205, .income), "收入 32.05 元")
        XCTAssertEqual(BillSpeech.amount(1, .expense), "支出 0.01 元")
    }

    func testNoMinusSignAndNoGrouping() {
        XCTAssertEqual(BillSpeech.amount(-3_200, .expense), "支出 32 元")
        XCTAssertEqual(BillSpeech.amount(9_999_999_999, .income), "收入 99999999.99 元")
    }

    func testDirectionIsTransferOnlyForPairedMoves() {
        let expense = Entry(date: Date(), amount: 3_200, accountID: UUID(), title: "午饭", category: "餐饮")
        var income = expense
        income.nature = .income
        var move = expense
        move.nature = .transfer
        XCTAssertEqual(BillSpeech.direction(of: expense), .expense)
        XCTAssertEqual(BillSpeech.direction(of: income), .income)
        XCTAssertEqual(BillSpeech.direction(of: move), .transfer)
        var saved = income
        saved.intoFixedSavings = true
        XCTAssertTrue(saved.intoFixedSavings)
        XCTAssertEqual(BillSpeech.direction(of: saved), .income)
    }

    func testLabelReadsInOrderWithoutGapsOrRepeats() {
        XCTAssertEqual(BillSpeech.label(["午饭", "餐饮", "招行储蓄卡", "支出 32 元", "今天"]), "午饭，餐饮，招行储蓄卡，支出 32 元，今天")
        XCTAssertEqual(BillSpeech.label(["餐饮", "餐饮", nil, "", "支出 32 元", "今天"]), "餐饮，支出 32 元，今天")
    }

    func testDisplayedAmountsSpeakTheirOwnSign() {
        XCTAssertEqual(BillSpeech.amount(displayed: "−42.00"), "支出 42 元")
        XCTAssertEqual(BillSpeech.amount(displayed: "+1,850.50"), "收入 1850.50 元")
        XCTAssertEqual(BillSpeech.amount(displayed: "500.00"), "转账 500 元")
        XCTAssertEqual(BillSpeech.amount(displayed: "−¥999,999,999.99"), "支出 999999999.99 元")
        XCTAssertEqual(BillSpeech.amount(displayed: Money.text(-3_205, currency: false).replacingOccurrences(of: "-", with: "−")), "支出 32.05 元")
    }

    func testHiddenOrNonMoneyTextIsNotSpoken() {
        XCTAssertNil(BillSpeech.amount(displayed: "••••"))
        XCTAssertNil(BillSpeech.amount(displayed: "¥••••"))
        XCTAssertNil(BillSpeech.amount(displayed: ""))
        XCTAssertNil(BillSpeech.amount(displayed: "超 12.00"))
    }
}
