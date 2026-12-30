import CloudKit
import SwiftData
import XCTest
@testable import SpendLogic

@MainActor final class StorageAndSyncTests: SpendTestCase {
    private func payload<T: Encodable>(_ v: T) throws -> Data {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        return try enc.encode(v)
    }

    private func event(_ author: String = "phone-b", seq: Int = 1, lamport: Int = 1, scope: String = "s", kind: SyncEvent.Kind = .add,
                       entity: String = "expense", id: String = "e", payload: Data? = nil, person: String = "friend") -> SyncEvent {
        SyncEvent(author: author, seq: seq, lamport: lamport, scope: scope, kind: kind, entity: entity, entityID: id,
                  time: Date(timeIntervalSince1970: 1_750_000_000), authorName: "Friend", payload: payload, person: person)
    }

    // MARK: Storage

    func testEverythingIsThereAfterReopeningTheStore() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let config = ModelConfiguration(schema: Self.schema, url: dir.appendingPathComponent("test.store"), cloudKitDatabase: .none)
        let when = day(2025, 1, 31, hour: 23, minute: 59)
        do {
            let first = try ModelContainer(for: Self.schema, configurations: config)
            let p = Profile(name: "Work"), t = Trip(name: "Oaxaca", start: day(2025, 1, 1), end: day(2025, 1, 31))
            let e = Expense(amount: 100, currency: "MXN", rate: 18.5, usdAmount: 5.41, category: "Groceries", note: "Café ñ 🍌", date: when)
            first.mainContext.insert(p); first.mainContext.insert(t); first.mainContext.insert(e)
            t.profile = p; e.profile = p
            t.places = [TripPlace(name: "Oaxaca", detail: "Mexico")]
            e.allocations = [Allocation(monthStart: when.monthStart, usd: 5.41, date: when)]
            try first.mainContext.save()
        }
        let second = try ModelContainer(for: Self.schema, configurations: config)
        let e = try XCTUnwrap(second.mainContext.fetch(FetchDescriptor<Expense>()).first)
        XCTAssertEqual(e.amount, 100); XCTAssertEqual(e.currency, "MXN"); XCTAssertEqual(e.rate, 18.5); XCTAssertEqual(e.usdAmount, 5.41)
        XCTAssertEqual(e.note, "Café ñ 🍌"); XCTAssertEqual(e.date, when)
        XCTAssertEqual(e.allocations.map(\.usd), [5.41]); XCTAssertEqual(e.allocations.first?.when, when)
        XCTAssertEqual(e.owner?.name, "Oaxaca"); XCTAssertEqual(e.owner?.total, 5.41)
        XCTAssertEqual(e.owner?.places.map(\.name), ["Oaxaca"])
    }

    func testBudgetsAreReadBack() {
        let t = trip(day(2025, 1, 1), day(2025, 1, 31)), plan = BudgetPlan(monthly: 1234.56, categories: ["Groceries": 99.99])
        EventLog.setBudget(plan, on: t)
        XCTAssertEqual(t.tripPlan, plan)
        let b = Budget(); b.categories = ["Other": 0.01]
        XCTAssertEqual(b.categories, ["Other": 0.01])
    }

    func testUnreadableStoredDataIsTreatedAsMissing() {
        let t = trip(day(2025, 1, 1), nil), b = Budget()
        XCTAssertNil(t.tripPlan); XCTAssertEqual(t.places, [])
        t.budgetJSON = "{broken"; t.placesJSON = "{broken"; b.categoryData = Data([0xFF, 0x00])
        XCTAssertNil(t.tripPlan); XCTAssertEqual(t.places, []); XCTAssertEqual(b.categories, [:])
        UserDefaults.standard.set("{broken", forKey: "pendingOver")
        XCTAssertNil(EventLog.popPendingOver())
    }

    // MARK: Merging friends' changes

    func testTheNewestEventWinsWhateverOrderItArrives() {
        let add = event(lamport: 1), edit = event(seq: 2, lamport: 2), gone = event("phone-a", lamport: 3, kind: .delete)
        for order in [[add, edit, gone], [gone, edit, add], [edit, gone, add]] { XCTAssertEqual(SyncCore.winner(order), gone) }
        let tieA = event("a", lamport: 5), tieB = event("b", lamport: 5)
        XCTAssertEqual(SyncCore.winner([tieA, tieB]), tieB); XCTAssertEqual(SyncCore.winner([tieB, tieA]), tieB)
        XCTAssertNil(SyncCore.winner([]))
        XCTAssertEqual(SyncCore.nextLamport(local: 3, seen: 7), 8)
    }

    func testAnEventSurvivesTheTripToICloudAndBack() {
        let zone = CKRecordZone.ID(zoneName: "z", ownerName: CKCurrentUserDefaultName), e = event(payload: Data("x".utf8))
        XCTAssertEqual(SyncEvent(record: e.record(in: zone)), e)
        let broken = e.record(in: zone); broken["lamport"] = nil
        XCTAssertNil(SyncEvent(record: broken))
        let odd = e.record(in: zone); odd["kind"] = "explode" as CKRecordValue
        XCTAssertNil(SyncEvent(record: odd))
    }

    /// A shared trip, June 1 to 10, and one $100 expense on it, as they arrive from another phone.
    private func receive(spansTrip: Bool, person: String) throws -> (trip: Trip, expense: Expense) {
        let tripID = UUID().uuidString, expenseID = UUID().uuidString
        let t = TripSnap(id: tripID, name: "Kyoto", startDate: day(2025, 6, 1), endDate: day(2025, 6, 10), createdAt: day(2025, 5, 1))
        let e = ExpenseSnap(id: expenseID, amount: 100, currency: "USD", rate: 1, usdAmount: 100, category: "Other", note: "", date: day(2025, 6, 1),
                            spansTrip: spansTrip, allocations: [AllocationSnap(id: UUID().uuidString, monthStart: day(2025, 6, 1), usd: 100, date: nil)])
        let events = [event(seq: 1, lamport: 1, scope: tripID, entity: "trip", id: tripID, payload: try payload(t), person: person),
                      event(seq: 2, lamport: 2, scope: tripID, id: expenseID, payload: try payload(e), person: person)]
        XCTAssertEqual(EventLog.apply(events, zoneOwner: "friend", in: ctx), 2)
        XCTAssertEqual(EventLog.apply(events, zoneOwner: "friend", in: ctx), 0, "receiving the same events twice must change nothing")
        return (try XCTUnwrap(ctx.fetch(FetchDescriptor<Trip>()).first), try XCTUnwrap(ctx.fetch(FetchDescriptor<Expense>()).first))
    }

    func testAFriendsExpenseCountsTowardTheSharedTrip() throws {
        let got = try receive(spansTrip: false, person: "friend")
        XCTAssertFalse(got.expense.isMine)
        XCTAssertEqual(got.trip.total, 100)
        XCTAssertEqual(got.trip.members.count, 1)
    }

    func testOurOwnWholeTripExpenseStillCountsAfterAReinstall() throws {
        EventLog.personID = "me"
        let got = try receive(spansTrip: true, person: "me")
        XCTAssertTrue(got.expense.isMine)
        XCTAssertEqual(got.trip.total, 100)
        EventLog.refreshScopes(profile)
        XCTAssertFalse(EventLog.events(scope: got.trip.id.uuidString, in: ctx).contains { $0.kind == .delete }, "friends were told it was deleted")
    }

    func testAnUnreadableEventIsSkipped() throws {
        let got = try receive(spansTrip: false, person: "friend"), scope = got.trip.id.uuidString
        EventLog.apply([event(seq: 3, lamport: 9, scope: scope, kind: .update, id: got.expense.id.uuidString, payload: Data("junk".utf8)),
                        event(seq: 4, lamport: 9, scope: scope, kind: .update, entity: "trip", id: scope, payload: nil),
                        event(seq: 5, lamport: 9, scope: scope, id: "not-a-uuid", payload: Data())], zoneOwner: "friend", in: ctx)
        XCTAssertEqual(got.trip.name, "Kyoto")
        XCTAssertEqual(got.trip.total, 100)
    }

    // MARK: Time zones

    func testAWeekHasTheSameKeyInEveryTimeZone() throws {
        let t = trip(day(2025, 6, 1), nil)
        var keys = Set<String>()
        for zone in ["Asia/Tokyo", "America/Los_Angeles", "UTC"] { try use(zone); keys.insert(EventLog.weekKey(t, from: day(2025, 6, 2))) }
        XCTAssertEqual(keys, ["\(t.id.uuidString)|2025-06-02"])
    }

    /// Known problem: a trip's first day is stored as a moment, not a calendar day, so it moves a day earlier once the phone
    /// is further west. Fixing it changes how trips are stored and shared. When that is done, this test says so.
    func testATripKeepsItsDatesWhenThePhoneTravelsWest() throws {
        try use("America/New_York")
        let t = trip(day(2025, 6, 1), day(2025, 6, 10))
        try use("America/Los_Angeles")
        XCTExpectFailure("Trip dates move a day earlier when the phone travels west") { XCTAssertEqual(t.start, day(2025, 6, 1)) }
    }
}
