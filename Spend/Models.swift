import SwiftUI
import SwiftData

/// One real transaction. Reports never read `usdAmount` directly; they read `allocations`.
@Model final class Expense {
    var id: UUID = UUID()
    var amount: Double
    var currency: String
    /// Units of `currency` per 1 USD, frozen when the expense was saved.
    var rate: Double
    var usdAmount: Double
    var category: String
    var note: String
    var date: Date
    var trip: Trip?
    @Relationship(deleteRule: .cascade, inverse: \Allocation.expense)
    var allocations: [Allocation] = []

    init(amount: Double, currency: String, rate: Double, usdAmount: Double,
         category: String, note: String, date: Date) {
        self.amount = amount
        self.currency = currency
        self.rate = rate
        self.usdAmount = usdAmount
        self.category = category
        self.note = note
        self.date = date
    }

    var isSpread: Bool { allocations.count > 1 }
}

/// Optional grouping for expenses ("Japan 2026"). Deleting a trip keeps its expenses.
@Model final class Trip {
    var name: String
    var createdAt: Date = Date()
    @Relationship(deleteRule: .nullify, inverse: \Expense.trip)
    var expenses: [Expense] = []

    init(name: String) { self.name = name }
}

/// A slice of an expense's USD value assigned to one reporting month.
@Model final class Allocation {
    var monthStart: Date
    var usd: Double
    var expense: Expense?

    init(monthStart: Date, usd: Double) {
        self.monthStart = monthStart
        self.usd = usd
    }
}

enum Allocator {
    /// Splits `usd` into `n` cent-exact parts that sum to the rounded total.
    static func split(_ usd: Double, into n: Int) -> [Double] {
        let n = max(n, 1)
        let cents = Int((usd * 100).rounded())
        let base = cents / n, extra = cents % n
        return (0..<n).map { Double(base + ($0 < extra ? 1 : 0)) / 100 }
    }
}

extension Date {
    var monthStart: Date { Calendar.current.dateInterval(of: .month, for: self)?.start ?? self }
    func addingMonths(_ n: Int) -> Date { Calendar.current.date(byAdding: .month, value: n, to: self) ?? self }
}

struct ExpenseCategory: Identifiable {
    let name: String
    let symbol: String
    let color: Color
    var id: String { name }
    /// Localized for display; `name` stays the English key stored in the database.
    var title: String { tr(name) }
}

enum Categories {
    static let all: [ExpenseCategory] = [
        .init(name: "Food & Drink", symbol: "fork.knife", color: Color(hex: 0xF2B632)),
        .init(name: "Groceries", symbol: "cart", color: Color(hex: 0x9BD45A)),
        .init(name: "Lodging", symbol: "bed.double", color: Color(hex: 0x7FB9E8)),
        .init(name: "Transportation", symbol: "car", color: Color(hex: 0x3FBFB0)),
        .init(name: "Flights", symbol: "airplane", color: Color(hex: 0x8FA5F0)),
        .init(name: "Shopping", symbol: "bag", color: Color(hex: 0xE58F6A)),
        .init(name: "Entertainment", symbol: "ticket", color: Color(hex: 0xB796E0)),
        .init(name: "US Expenses", symbol: "dollarsign.circle", color: Color(hex: 0xD9C9A0)),
        .init(name: "Other", symbol: "ellipsis.circle", color: Color(hex: 0x9AAFB0)),
    ]
    static func info(_ name: String) -> ExpenseCategory {
        all.first { $0.name == name } ?? all[all.count - 1]
    }
}

func usd(_ v: Double) -> String { v.formatted(.currency(code: "USD")) }
