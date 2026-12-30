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
    /// Only meaningful when `spansTrip`: the trip this expense is spread across. (Older builds also tagged expenses by
    /// hand through this; those are dated expenses now and `spansTrip` stays false.)
    var trip: Trip?
    /// Spread evenly over every day of `trip` instead of belonging to one date.
    var spansTrip: Bool = false
    /// "daily", "weekly" or "monthly" on the expense that generates the repeats; nil on everything else.
    var repeatRule: String?
    /// Next occurrence to generate: `date` plus this many steps of `repeatRule`.
    var repeatIndex: Int = 1
    /// Ties a repeating expense to the copies generated from it.
    var seriesID: UUID?
    var profile: Profile?
    /// Device id of the friend who recorded this expense and shared it with us; nil on our own expenses.
    var authorID: String?
    var authorName: String?
    /// For a friend's expense: the shared trip it belongs to. Their dates never decide that, our trips might overlap.
    var sharedTripID: UUID?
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
    /// Pre-paid expenses: flights, lodging, and anything spread across a whole trip. The budget can leave these out.
    var isPrepaid: Bool { spansTrip || category == "Flights" || category == "Lodging" }
    /// Recorded on this phone, as opposed to received from a friend (those are read-only here).
    var isMine: Bool { authorID == nil }

    /// The trip this expense counts toward: the one it spans, else the trip its date falls in.
    var owner: Trip? {
        if let sharedTripID { return profile?.trips.first { $0.id == sharedTripID } }
        return spansTrip ? trip : profile?.trips.trip(on: date)
    }

    /// USD attributable to the days `from...to` of `trip`. A trip-spanning expense is prorated by day; any other
    /// expense counts in full when its date is inside the window.
    func share(of trip: Trip, from: Date, to: Date) -> Double {
        let cal = Calendar.current
        let a = cal.startOfDay(for: from), b = cal.startOfDay(for: to)
        guard spansTrip else {
            let d = cal.startOfDay(for: date)
            return d >= a && d <= b ? usdAmount : 0
        }
        let lo = max(a, trip.start), hi = min(b, trip.lastDay)
        guard hi >= lo else { return 0 }
        let days = cal.dayCount(from: lo, through: hi)
        return usdAmount * Double(days) / Double(max(trip.dayCount, 1))
    }
}

/// A named date range ("Oaxaca", Oct 12-20), or an ongoing trip with no end date. Every expense of the profile dated
/// inside the range belongs to the trip; nothing is tagged by hand, and every expense must fall inside some trip.
/// Deleting a trip keeps its expenses.
@Model final class Trip {
    var id: UUID = UUID()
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
    @Relationship(deleteRule: .cascade, inverse: \Budget.trip)
    var budget: Budget?
    /// "owner" if this phone's iCloud holds the shared trip, "participant" if it was shared with us, "" if not shared.
    var cloudRole: String = ""
    /// For a participant: the iCloud user that owns the shared trip's zone.
    var cloudZoneOwner: String = ""
    var isShared: Bool { !cloudRole.isEmpty }
    /// The trip's own budget (JSON of a `BudgetPlan`), shared with everyone on the trip. Empty means the trip follows the
    /// owner-of-this-phone's budget under Budget.
    var budgetJSON: String = ""
    var tripPlan: BudgetPlan? {
        budgetJSON.isEmpty ? nil : budgetJSON.data(using: .utf8).flatMap { try? JSONDecoder().decode(BudgetPlan.self, from: $0) }
    }
    var usesTripPlan: Bool { isShared || !budgetJSON.isEmpty }
    /// Where the trip goes (JSON of `[TripPlace]`), shared with everyone on the trip. Its stories tell their history.
    var placesJSON: String = ""
    var places: [TripPlace] {
        get { placesJSON.data(using: .utf8).flatMap { try? JSONDecoder().decode([TripPlace].self, from: $0) } ?? [] }
        set { placesJSON = (try? JSONEncoder().encode(newValue)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    }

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
    var dayCount: Int { Calendar.current.dayCount(from: start, through: lastDay) }

    /// The profile's expenses that count toward this trip. Trips can overlap (an ongoing "Home" under a vacation), so
    /// a dated expense belongs only to the trip that `trip(on:)` resolves, the same one the entry form shows.
    var members: [Expense] {
        (profile?.expenses ?? []).filter { $0.owner?.persistentModelID == persistentModelID }
    }

    /// Call before deleting the trip: expenses spread across it become ordinary expenses dated on its first day.
    @MainActor func detachSpreadExpenses() {
        for e in (profile?.expenses ?? []) where e.spansTrip && e.trip?.persistentModelID == persistentModelID {
            e.spansTrip = false
            e.trip = nil
            e.date = start
            if e.isMine { EventLog.recordSaved(e) }
        }
    }

    /// The pre-paid expenses' share (flights, lodging, whole-trip) inside `from...to`, in total and by category.
    func prepaid(from: Date, to: Date) -> (total: Double, byCategory: [String: Double]) {
        var byCategory: [String: Double] = [:]
        for e in members where e.isPrepaid {
            let v = e.share(of: self, from: from, to: to)
            if v > 0 { byCategory[e.category, default: 0] += v }
        }
        return (byCategory.values.reduce(0, +), byCategory)
    }

    /// What to tell the user before deleting this trip and its expenses.
    var deleteWarning: String {
        let all = members
        let mine = all.filter(\.isMine).count, others = all.count - mine
        var parts = [mine == 0 ? tr("This deletes the trip.")
                     : mine == 1 ? tr("This deletes the trip and its 1 expense.") : tr("This deletes the trip and its %lld expenses.", mine)]
        if others > 0 { parts.append(tr("%lld expenses from friends are removed from this phone too.", others)) }
        if isShared { parts.append(tr("Your friends keep their own copies; nothing is deleted from their phones.")) }
        parts.append(tr("This can't be undone."))
        return parts.joined(separator: " ")
    }

    /// Call before deleting the trip: stops sharing it and removes the friends' expenses that were copied into it.
    /// Our own expenses stay, and the friend keeps their copy of the trip.
    @MainActor func leaveShare(_ ctx: ModelContext) {
        EventLog.leave(self)
        for e in (profile?.expenses ?? []) where e.sharedTripID == id { ctx.delete(e) }
    }
    var total: Double { members.reduce(0) { $0 + $1.usdAmount } }
}

extension Collection where Element == Trip {
    /// The trip an expense dated `date` falls into. If trips overlap, the one that started last wins.
    func trip(on date: Date) -> Trip? { filter { $0.contains(date) }.max { $0.start < $1.start } }
}

/// A trip's spending limit: one overall amount per period (whole trip, each week, or each month), optionally with
/// separate limits per category. All amounts are USD.
@Model final class Budget {
    var id: UUID = UUID()
    var trip: Trip?
    /// "trip", "week" or "month".
    var period: String = "trip"
    var amount: Double = 0
    /// JSON `[category: amount]`. Stored as data because SwiftData handles dictionaries poorly.
    var categoryData: Data?

    init(period: String = "trip") { self.period = period }

    var categories: [String: Double] {
        get { categoryData.flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } ?? [:] }
        set { categoryData = try? JSONEncoder().encode(newValue) }
    }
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
    var id: UUID = UUID()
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
        guard let cents = Int(exactly: (usd * 100).rounded()) else { return Array(repeating: usd / Double(n), count: n) }
        let base = cents / n, extra = cents % n
        return (0..<n).map { Double(base + ($0 < extra ? 1 : 0)) / 100 }
    }
}

extension Calendar {
    /// Calendar days from `a` to `b`, counting both. Measured noon to noon: where clocks change at midnight (Chile, Egypt) a
    /// day can start at 1:00, and counting from there to a later midnight would lose a day.
    func dayCount(from a: Date, through b: Date) -> Int {
        let noon = { (d: Date) in self.date(bySettingHour: 12, minute: 0, second: 0, of: d) ?? d }
        return (dateComponents([.day], from: noon(a), to: noon(b)).day ?? 0) + 1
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

enum RepeatRule: String, CaseIterable, Identifiable {
    case daily, weekly, monthly
    var id: String { rawValue }
    var title: String { tr(rawValue.capitalized) }
    var unit: Calendar.Component { self == .daily ? .day : self == .weekly ? .weekOfYear : .month }
}

/// Turns repeating expenses into real ones. Each source expense remembers `repeatIndex`, the next occurrence to
/// create; occurrences are only made up to today, and any that fall outside every trip are skipped.
enum RepeatEngine {
    @MainActor static func run(_ ctx: ModelContext) {
        let today = Calendar.current.startOfDay(for: Date())
        let sources = ((try? ctx.fetch(FetchDescriptor<Expense>())) ?? []).filter { $0.repeatRule != nil }
        var made = 0
        for src in sources {
            guard let rule = src.repeatRule.flatMap(RepeatRule.init(rawValue:)) else { src.repeatRule = nil; continue }
            let base = Calendar.current.startOfDay(for: src.date)
            while made < 400, let when = Calendar.current.date(byAdding: rule.unit, value: max(src.repeatIndex, 1), to: base),
                  when <= today {
                src.repeatIndex = max(src.repeatIndex, 1) + 1
                guard src.profile?.trips.trip(on: when) != nil else { continue }
                let copy = Expense(amount: src.amount, currency: src.currency, rate: src.rate, usdAmount: src.usdAmount,
                                   category: src.category, note: src.note, date: when)
                ctx.insert(copy)
                copy.profile = src.profile
                copy.seriesID = src.seriesID
                copy.allocations.append(Allocation(monthStart: when.monthStart, usd: src.usdAmount, date: when))
                EventLog.recordSaved(copy)
                made += 1
            }
        }
    }

    /// First occurrence index after today, for a source whose rule was just changed.
    static func nextIndex(for rule: RepeatRule, from date: Date) -> Int {
        let today = Calendar.current.startOfDay(for: Date())
        let base = Calendar.current.startOfDay(for: date)
        var k = 1
        while k < 5000, let d = Calendar.current.date(byAdding: rule.unit, value: k, to: base), d <= today { k += 1 }
        return k
    }
}
