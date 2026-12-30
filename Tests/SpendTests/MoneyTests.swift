import XCTest
@testable import SpendLogic

@MainActor final class MoneyTests: SpendTestCase {
    func testSplitKeepsEveryCent() {
        XCTAssertEqual(Allocator.split(100, into: 3), [33.34, 33.33, 33.33])
        XCTAssertEqual(Allocator.split(0.02, into: 3), [0.01, 0.01, 0])
        for total in [0, 0.01, 0.1, 19.99, 1234.56, 99_999.99] {
            for n in 1...31 {
                let parts = Allocator.split(total, into: n)
                XCTAssertEqual(parts.count, n)
                XCTAssertEqual(parts.reduce(0) { $0 + Int(($1 * 100).rounded()) }, Int((total * 100).rounded()), "\(total) into \(n)")
            }
        }
    }

    func testSplitIntoNothingKeepsTheTotal() { XCTAssertEqual(Allocator.split(12.34, into: 0), [12.34]) }

    func testSplitOfAnAmountTooBigToCountInCentsDoesNotCrash() {
        XCTAssertEqual(Allocator.split(1e20, into: 2), [5e19, 5e19])
    }

    func testConversionRoundsToTheCent() {
        XCTAssertEqual(Money.usd(100, rate: 18.5), 5.41)
        XCTAssertEqual(Money.usd(1000, rate: 150), 6.67)
        XCTAssertEqual(Money.usd(19.99, rate: 1), 19.99)
    }

    func testTypedAmounts() {
        XCTAssertEqual(Money.parse("12.50"), 12.5)
        XCTAssertEqual(Money.parse("12,50"), 12.5)
        XCTAssertEqual(Money.parse(""), 0)
        XCTAssertEqual(Money.parse("abc"), 0)
        for v in [12, 12.5, 0.01, 1234.56] { XCTAssertEqual(Money.parse(Money.text(v)), v) }
        XCTAssertEqual(Money.text(12), "12")
    }

    func testHugeAndTinyAmountsCanBeOpenedAgain() {
        for v in [1e20, 0.00001] {
            XCTAssertEqual(Money.parse(Money.text(v)), v)
            XCTAssertTrue(Money.text(v).allSatisfy { $0.isNumber || $0 == "." }, "the budget field would change \(Money.text(v))")
        }
    }

    // MARK: Exchange rates

    private func cache(_ rates: Data) { UserDefaults.standard.set(rates, forKey: "rates") }

    func testRatesFallBackWhenNothingOrGarbageIsCached() {
        XCTAssertEqual(CurrencyStore().rate(for: "MXN"), 18.5)
        cache(Data("not json".utf8))
        XCTAssertEqual(CurrencyStore().rate(for: "MXN"), 18.5)
    }

    func testCachedRatesReplaceTheEstimates() throws {
        cache(try JSONEncoder().encode(["MXN": 20.0]))
        XCTAssertEqual(CurrencyStore().rate(for: "MXN"), 20)
        XCTAssertEqual(CurrencyStore().rate(for: "EUR"), 0.92)
    }

    func testAZeroRateIsIgnored() throws {
        cache(try JSONEncoder().encode(["MXN": 0.0, "XXX": 0.0]))
        let fx = CurrencyStore()
        XCTAssertEqual(fx.rate(for: "MXN"), 18.5)
        XCTAssertFalse(fx.allCodes.contains("XXX"))
        XCTAssertTrue(Money.usd(100, rate: fx.rate(for: "MXN")).isFinite)
    }

    func testRecentCurrenciesKeepTheLastFive() {
        let fx = CurrencyStore()
        for c in ["JPY", "GBP", "CAD", "JPY"] { fx.noteUsed(c) }
        XCTAssertEqual(fx.recents, ["JPY", "CAD", "GBP", "USD", "MXN"])
        XCTAssertEqual(CurrencyStore().lastUsed, "JPY")
    }
}
