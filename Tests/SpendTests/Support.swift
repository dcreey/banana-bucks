import SwiftData
import XCTest
@testable import SpendLogic

/// A database in memory, a known time zone and clean settings for every test. XCTest runs these one at a time, which
/// matters because the time zone and the settings are shared by the whole process.
@MainActor class SpendTestCase: XCTestCase {
    static let schema = Schema([Expense.self, Allocation.self, Trip.self, Budget.self, ExpenseEvent.self, Profile.self])
    private static let keys = ["deviceID", "personID", "shareName", "activeProfile", "personNames", "eventSeq", "eventLamport", "budgetPlans",
                               "pendingOver", "handledWeeks", "toldWeeks", "tripJoinedAt", "announcedName", "rates", "ratesUpdated",
                               "recentCurrencies"]
    var container: ModelContainer!
    var ctx: ModelContext { container.mainContext }
    var profile: Profile!

    override func setUp() async throws {
        clearSettings()
        try use("UTC")
        container = try ModelContainer(for: Self.schema, configurations: ModelConfiguration(schema: Self.schema, isStoredInMemoryOnly: true,
                                                                                          cloudKitDatabase: .none))
        profile = Profile(name: "Personal")
        ctx.insert(profile)
    }

    override func tearDown() async throws {
        profile = nil
        container = nil
        NSTimeZone.resetSystemTimeZone()
        NSTimeZone.default = NSTimeZone.system
        clearSettings()
    }

    private func clearSettings() { Self.keys.forEach(UserDefaults.standard.removeObject(forKey:)) }

    /// Puts the "phone" in a time zone.
    func use(_ zone: String) throws {
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: zone))
        XCTAssertEqual(Calendar.current.timeZone.identifier, TimeZone(identifier: zone)?.identifier, "the time zone did not change")
    }

    /// A moment on a calendar day in the phone's time zone.
    func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 0, minute: Int = 0) -> Date {
        let date = Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: hour, minute: minute))!
        return hour == 0 && minute == 0 ? Calendar.current.startOfDay(for: date) : date
    }

    @discardableResult
    func trip(_ start: Date, _ end: Date?, name: String = "Trip") -> Trip {
        let t = Trip(name: name, start: start, end: end)
        ctx.insert(t)
        t.profile = profile
        return t
    }

    @discardableResult
    func expense(_ usd: Double, on date: Date, category: String = "Other", spanning t: Trip? = nil) -> Expense {
        let e = Expense(amount: usd, currency: "USD", rate: 1, usdAmount: usd, category: category, note: "", date: t?.start ?? date)
        ctx.insert(e)
        e.profile = profile
        if let t { e.spansTrip = true; e.trip = t }
        return e
    }
}
