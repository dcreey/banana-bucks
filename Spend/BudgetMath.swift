import Foundation

// The budget and report arithmetic, kept out of the views so the unit tests can run it on a Mac without a simulator.

/// Amounts as people type them, and as they are stored.
enum Money {
    /// What was typed, with either a comma or a point for the decimals. Nothing, or something unreadable, is 0.
    static func parse(_ text: String) -> Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    /// An amount as text to edit: "12" for 12, "12.5" for 12.5.
    /// Never "1e+20": the budget field keeps only digits and separators, and would read that as 120.
    static func text(_ v: Double) -> String {
        if v.rounded() == v { return String(format: "%.0f", v) }
        let s = String(v)
        return s.contains("e") ? String(format: "%.10f", v) : s
    }
    /// `amount` in dollars, to the cent. `rate` is units of the currency per dollar.
    static func usd(_ amount: Double, rate: Double) -> Double { (amount / rate * 100).rounded() / 100 }
}

/// One monthly spending limit, plus optional monthly limits per category, kept per profile. It applies to every trip:
/// a trip, week or month gets the share of a month it covers. All amounts are USD.
struct BudgetPlan: Codable, Equatable {
    var monthly = 0.0
    var categories: [String: Double] = [:]

    var isEmpty: Bool { monthly <= 0 && !categories.values.contains { $0 > 0 } }

    /// The part of `monthly` that `from...to` covers, counting each calendar month by the fraction of it the range takes.
    func allowance(_ monthly: Double, from: Date, to: Date) -> Double {
        let cal = Calendar.current
        var total = 0.0
        var cursor = from.monthStart
        while cursor <= to {
            let next = cal.date(byAdding: .month, value: 1, to: cursor) ?? to.addingTimeInterval(86400)
            let lo = max(cursor, from), hi = min(cal.date(byAdding: .day, value: -1, to: next) ?? next, to)
            let days = cal.dayCount(from: lo, through: hi)
            let inMonth = cal.range(of: .day, in: .month, for: cursor)?.count ?? 30
            total += monthly * Double(days) / Double(inMonth)
            cursor = cal.startOfDay(for: next)      // a month or week can start at 1:00 where clocks change at midnight
        }
        return total
    }

    typealias Figures = (total: (Double, Double), prepaid: Double, factor: Double)

    /// What a period shows. With pre-paid trip expenses hidden, they come out of what was spent, and the budget shrinks
    /// by the same amount: a trip's budget is cut by everything pre-paid for the whole trip, and each period gets its
    /// share of what remains. If the pre-paid amount already exceeds the trip's budget, nothing is left to spend.
    func figures(for trip: Trip, spent: Double, from: Date, to: Date, hidePrepaid: Bool) -> Figures {
        let allowed = allowance(monthly, from: from, to: to)
        guard hidePrepaid else { return ((spent, allowed), 0, 1) }
        let hidden = trip.prepaid(from: from, to: to).total
        let tripBudget = allowance(monthly, from: trip.start, to: trip.lastDay)
        let tripPrepaid = trip.prepaid(from: trip.start, to: trip.lastDay).total
        let factor = tripBudget > 0 ? max(tripBudget - tripPrepaid, 0) / tripBudget : 1
        return ((max(spent - hidden, 0), allowed * factor), hidden, factor)
    }
}

struct CategoryTotal: Identifiable {
    let name: String
    let total: Double
    var id: String { name }
}

enum ReportScope: String, CaseIterable, Identifiable {
    case month = "Month", week = "Week", trip = "Trip"
    var id: String { rawValue }
}

/// One week or month of a trip, clipped to the trip's dates, with what was spent in it.
struct TripBucket: Identifiable {
    let id: Date
    let from: Date
    let to: Date
    let members: [Expense]
    /// What was spent on, biggest first.
    let cats: [CategoryTotal]
    var total: Double { cats.reduce(0) { $0 + $1.total } }
}

extension Trip {
    /// Weeks or months that have started, newest first. A trip that hasn't begun has none.
    func buckets(_ scope: ReportScope) -> [TripBucket] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let unit: Calendar.Component = scope == .week ? .weekOfYear : .month
        let all = members
        var out: [TripBucket] = []
        var cursor = scope == .week ? start.weekStart : start.monthStart
        while cursor <= min(lastDay, today), out.count < 400 {
            let next = cal.date(byAdding: unit, value: 1, to: cursor) ?? lastDay.addingTimeInterval(86400)
            let from = max(cursor, start)
            let to = min(cal.date(byAdding: .day, value: -1, to: next) ?? next, lastDay)
            var sums: [String: Double] = [:]
            var inside: [Expense] = []
            for e in all {
                let share = e.share(of: self, from: from, to: to)
                if share > 0 { sums[e.category, default: 0] += share; inside.append(e) }
            }
            let cats = sums.map { CategoryTotal(name: $0.key, total: $0.value) }.sorted { $0.total > $1.total }
            out.append(TripBucket(id: cursor, from: from, to: to,
                                  members: inside.sorted { $0.date > $1.date }, cats: cats))
            cursor = cal.startOfDay(for: next)      // a month or week can start at 1:00 where clocks change at midnight
        }
        return out.reversed()
    }
}

extension Date {
    /// The Monday on or before this date.
    var weekStart: Date {
        var cal = Calendar.current
        cal.firstWeekday = 2
        return cal.dateInterval(of: .weekOfYear, for: self)?.start ?? self
    }
    func addingWeeks(_ n: Int) -> Date { Calendar.current.date(byAdding: .weekOfYear, value: n, to: self) ?? self }
}
