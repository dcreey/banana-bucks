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
    var profile: Profile?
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

/// A named date range ("Oaxaca", Oct 12-20), or an ongoing trip with no end date. Every expense of the profile dated
/// inside the range belongs to the trip; nothing is tagged by hand, and every expense must fall inside some trip.
/// Deleting a trip keeps its expenses.
@Model final class Trip {
    var name: String
    var createdAt: Date = Date()
    /// Nil only on trips saved before trips had dates; `RootView.bootstrapProfiles` fills them in.
    var startDate: Date?
    /// Nil means the trip is ongoing, with no expiration.
    var endDate: Date?
    var profile: Profile?
    /// Legacy manual tag from before trips were date-based. Only read to derive dates for old trips.
    @Relationship(deleteRule: .nullify, inverse: \Expense.trip)
    var expenses: [Expense] = []

    init(name: String, start: Date, end: Date?) {
        self.name = name
        self.startDate = Calendar.current.startOfDay(for: start)
        self.endDate = end.map { Calendar.current.startOfDay(for: $0) }
    }

    var start: Date { Calendar.current.startOfDay(for: startDate ?? createdAt) }
    var isOngoing: Bool { endDate == nil }
    /// Last day of a dated trip; nil while ongoing.
    var end: Date? { endDate.map { max(Calendar.current.startOfDay(for: $0), start) } }
    /// The last day to show or chart: the end date, or today (at least the start day) while ongoing.
    var lastDay: Date { end ?? max(Calendar.current.startOfDay(for: Date()), start) }
    func contains(_ date: Date) -> Bool {
        let day = Calendar.current.startOfDay(for: date)
        return day >= start && day <= (end ?? .distantFuture)
    }
    var isActive: Bool { contains(Date()) }
    var isUpcoming: Bool { start > Calendar.current.startOfDay(for: Date()) }
    var dayCount: Int { (Calendar.current.dateComponents([.day], from: start, to: lastDay).day ?? 0) + 1 }

    /// The profile's expenses dated within the trip.
    var members: [Expense] { (profile?.expenses ?? []).filter { contains($0.date) } }
    var total: Double { members.reduce(0) { $0 + $1.usdAmount } }
}

extension Collection where Element == Trip {
    /// The trip an expense dated `date` falls into. If trips overlap, the one that started last wins.
    func trip(on date: Date) -> Trip? { filter { $0.contains(date) }.max { $0.start < $1.start } }
}

/// A separate set of expenses and trips (e.g. Personal, Work). Nothing is shared between profiles.
@Model final class Profile {
    var id: UUID = UUID()
    var name: String
    /// Small square JPEG shown next to the name.
    @Attribute(.externalStorage) var photo: Data?
    var createdAt: Date = Date()
    @Relationship(deleteRule: .cascade, inverse: \Expense.profile) var expenses: [Expense] = []
    @Relationship(deleteRule: .cascade, inverse: \Trip.profile) var trips: [Trip] = []

    init(name: String) { self.name = name }
}

extension Collection where Element == Profile {
    /// The profile whose id is stored under "activeProfile", falling back to the first one.
    func active(_ id: String) -> Profile? { first { $0.id.uuidString == id } ?? first }
}

/// A slice of an expense's USD value assigned to one reporting month.
@Model final class Allocation {
    var monthStart: Date
    var usd: Double
    /// The exact date the user chose for this slice (nil on allocations saved before custom dates existed).
    var date: Date?
    var expense: Expense?

    var when: Date { date ?? monthStart }

    init(monthStart: Date, usd: Double, date: Date? = nil) {
        self.monthStart = monthStart
        self.usd = usd
        self.date = date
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
