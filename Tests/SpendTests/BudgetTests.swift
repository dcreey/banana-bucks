import XCTest
@testable import SpendLogic

@MainActor final class BudgetTests: SpendTestCase {
    private let plan = BudgetPlan(monthly: 310)

    // MARK: A period's share of the monthly budget

    func testAFullMonthGetsTheWholeBudget() {
        XCTAssertEqual(plan.allowance(310, from: day(2025, 1, 1), to: day(2025, 1, 31)), 310, accuracy: 1e-9)
        XCTAssertEqual(plan.allowance(310, from: day(2025, 2, 1), to: day(2025, 2, 28)), 310, accuracy: 1e-9)
        XCTAssertEqual(plan.allowance(290, from: day(2024, 2, 1), to: day(2024, 2, 29)), 290, accuracy: 1e-9)
        XCTAssertEqual(plan.allowance(100, from: day(2025, 1, 1), to: day(2025, 12, 31)), 1200, accuracy: 1e-9)
    }

    func testAWeekAcrossTwoMonthsTakesFromBoth() {
        // 2 of January's 31 days and 5 of February's 28
        XCTAssertEqual(plan.allowance(310, from: day(2025, 1, 30), to: day(2025, 2, 5)), 310 * 2 / 31 + 310 * 5 / 28, accuracy: 1e-9)
    }

    func testDaylightSavingDoesNotChangeTheBudget() throws {
        // Clocks change at 2:00 in New York, and at midnight in Santiago and Cairo, where that day starts at 1:00.
        for (zone, month) in [("America/New_York", 3), ("America/New_York", 11), ("America/Santiago", 9), ("America/Santiago", 4), ("Africa/Cairo", 4)] {
            try use(zone)
            let first = day(2025, month, 1), days = Calendar.current.range(of: .day, in: .month, for: first)!.count
            for d in 1...days {
                XCTAssertEqual(plan.allowance(Double(days), from: day(2025, month, d), to: day(2025, month, days)), Double(days - d + 1),
                               accuracy: 1e-9, "\(zone) from day \(d)")
                XCTAssertEqual(trip(day(2025, month, d), day(2025, month, days)).dayCount, days - d + 1, "\(zone) from day \(d)")
            }
        }
    }

    // MARK: Weeks and months

    func testWeeksStartOnMonday() {
        XCTAssertEqual(day(2025, 6, 15, hour: 23, minute: 59).weekStart, day(2025, 6, 9))   // a Sunday
        XCTAssertEqual(day(2025, 6, 16).weekStart, day(2025, 6, 16))                         // a Monday
    }

    func testBucketsAreClippedToTheTripAndNewestFirst() {
        let t = trip(day(2025, 1, 29), day(2025, 2, 11))
        XCTAssertEqual(t.buckets(.week).map(\.from), [day(2025, 2, 10), day(2025, 2, 3), day(2025, 1, 29)])
        XCTAssertEqual(t.buckets(.week).map(\.to), [day(2025, 2, 11), day(2025, 2, 9), day(2025, 2, 2)])
        XCTAssertEqual(t.buckets(.month).map(\.from), [day(2025, 2, 1), day(2025, 1, 29)])
    }

    func testATripThatHasNotStartedHasNoWeeks() {
        XCTAssertTrue(trip(day(2200, 1, 1), day(2200, 1, 31)).buckets(.week).isEmpty)
    }

    func testMonthEndExpensesLandInTheirOwnMonth() throws {
        try use("America/Mexico_City")
        let t = trip(day(2025, 1, 1), day(2025, 2, 28))
        expense(10, on: day(2025, 1, 31, hour: 23, minute: 59))
        expense(20, on: day(2025, 2, 1))
        XCTAssertEqual(t.buckets(.month).map(\.total), [20, 10])
    }

    func testWeeksAndMonthsAddUpToTheTrip() throws {
        for (zone, month) in [("UTC", 1), ("America/New_York", 3), ("America/Santiago", 9), ("Africa/Cairo", 4)] {
            try use(zone)
            for start in 1...10 {
                let t = trip(day(2024, month, start), day(2024, month + 1, 20))
                for d in 0..<t.dayCount { expense(1.25, on: Calendar.current.date(byAdding: .day, value: d, to: t.start)!.addingTimeInterval(7200)) }
                expense(700, on: t.start, category: "Flights", spanning: t)
                XCTAssertEqual(t.total, 700 + 1.25 * Double(t.dayCount), accuracy: 1e-6)
                for scope in [ReportScope.week, .month] {
                    XCTAssertEqual(t.buckets(scope).reduce(0) { $0 + $1.total }, t.total, accuracy: 1e-6, "\(zone) \(scope) from day \(start)")
                }
                t.members.forEach(ctx.delete)
                ctx.delete(t)
                try ctx.save()
            }
        }
    }

    // MARK: What counts

    func testAWholeTripExpenseIsSpreadByDay() {
        let t = trip(day(2025, 6, 1), day(2025, 6, 10))
        let e = expense(100, on: t.start, spanning: t)
        XCTAssertEqual(e.share(of: t, from: day(2025, 6, 1), to: day(2025, 6, 3)), 30, accuracy: 1e-9)
        XCTAssertEqual(e.share(of: t, from: day(2025, 6, 9), to: day(2025, 6, 30)), 20, accuracy: 1e-9)
        XCTAssertEqual(e.share(of: t, from: day(2025, 7, 1), to: day(2025, 7, 3)), 0)
    }

    func testOverlappingTripsCountAnExpenseOnce() {
        let home = trip(day(2025, 1, 1), nil, name: "Home"), away = trip(day(2025, 6, 1), day(2025, 6, 7), name: "Away")
        expense(5, on: day(2025, 5, 31, hour: 23)); expense(7, on: day(2025, 6, 7, hour: 23)); expense(11, on: day(2025, 6, 8))
        XCTAssertEqual(home.total, 16)
        XCTAssertEqual(away.total, 7)
    }

    func testHidingPrepaidExpenses() {
        let t = trip(day(2025, 1, 1), day(2025, 1, 31))
        expense(100, on: day(2025, 1, 2), category: "Flights"); expense(40, on: day(2025, 1, 3), category: "Groceries")
        let shown = plan.figures(for: t, spent: t.total, from: t.start, to: t.lastDay, hidePrepaid: false)
        XCTAssertEqual(shown.total.0, 140); XCTAssertEqual(shown.total.1, 310, accuracy: 1e-9)
        let hidden = plan.figures(for: t, spent: t.total, from: t.start, to: t.lastDay, hidePrepaid: true)
        XCTAssertEqual(hidden.total.0, 40); XCTAssertEqual(hidden.total.1, 210, accuracy: 1e-9)
        XCTAssertEqual(hidden.prepaid, 100)
        expense(900, on: day(2025, 1, 4), category: "Lodging")
        XCTAssertEqual(plan.figures(for: t, spent: t.total, from: t.start, to: t.lastDay, hidePrepaid: true).total.1, 0)
    }

    func testAnEmptyTripAndAnEmptyPlan() {
        let t = trip(day(2025, 1, 1), day(2025, 1, 7))
        XCTAssertEqual(t.total, 0)
        XCTAssertEqual(t.prepaid(from: t.start, to: t.lastDay).total, 0)
        XCTAssertTrue(BudgetPlan().isEmpty)
        XCTAssertTrue(BudgetPlan(categories: ["Other": 0]).isEmpty)
        XCTAssertFalse(BudgetPlan(categories: ["Other": 5]).isEmpty)
        XCTAssertEqual(BudgetPlan().figures(for: t, spent: 5, from: t.start, to: t.lastDay, hidePrepaid: true).total.1, 0)
    }

    // MARK: Repeating expenses

    func testMonthlyRepeatsFromThe31stUseTheMonthsLastDay() throws {
        trip(day(2024, 1, 1), day(2024, 5, 31))
        let e = expense(50, on: day(2024, 1, 31))
        e.repeatRule = "monthly"
        RepeatEngine.run(ctx)
        RepeatEngine.run(ctx)      // running again must not make them twice
        XCTAssertEqual(profile.expenses.map(\.date).sorted(),
                       [day(2024, 1, 31), day(2024, 2, 29), day(2024, 3, 31), day(2024, 4, 30), day(2024, 5, 31)])
    }

    func testAnUnknownRepeatRuleIsDropped() {
        trip(day(2024, 1, 1), nil)
        let e = expense(50, on: day(2024, 1, 31))
        e.repeatRule = "yearly"
        RepeatEngine.run(ctx)
        XCTAssertNil(e.repeatRule)
        XCTAssertEqual(profile.expenses.count, 1)
    }
}
