import SwiftData
import XCTest
@testable import SpendLogic

@MainActor final class AuditEdgeCaseTests: SpendTestCase {
    private func payload<T: Encodable>(_ v: T) throws -> Data {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        return try enc.encode(v)
    }

    func testSanitizeInputAllowsAtMostOneDecimalSeparator() {
        XCTAssertEqual(Money.sanitizeInput("12.34"), "12.34")
        XCTAssertEqual(Money.sanitizeInput("12.3.4"), "12.34")
        XCTAssertEqual(Money.sanitizeInput("12,3.4"), "12,34")
        XCTAssertEqual(Money.sanitizeInput("$1,2a3"), "1,23")
        XCTAssertEqual(Money.parse(Money.sanitizeInput("12.3.4")), 12.34)
    }

    func testNonFiniteMoneyValuesAndInvalidRatesAreSafe() {
        XCTAssertEqual(Money.parse("inf"), 0)
        XCTAssertEqual(Money.parse("nan"), 0)
        XCTAssertEqual(Money.text(.infinity), "0")
        XCTAssertEqual(Money.text(.nan), "0")
        XCTAssertEqual(Money.usd(100, rate: 0), 0)
        XCTAssertEqual(Money.usd(100, rate: -5), 0)
        XCTAssertEqual(Money.usd(100, rate: .infinity), 0)
        XCTAssertEqual(Money.usd(.nan, rate: 1), 0)
    }

    func testAllowanceReturnsZeroForInvertedRange() {
        let plan = BudgetPlan(monthly: 310)
        XCTAssertEqual(plan.allowance(310, from: day(2025, 2, 10), to: day(2025, 2, 5)), 0)
    }

    func testEffectivePlanResolutionAndMalformedPlansJSON() {
        XCTAssertEqual(BudgetPlan.plans(from: "{broken"), [:])
        let t = trip(day(2025, 6, 1), day(2025, 6, 10))
        let profilePlan = BudgetPlan(monthly: 500)
        let plans = [profile.id.uuidString: profilePlan]
        XCTAssertEqual(t.effectivePlan(profilePlans: plans), profilePlan)

        let sharedPlan = BudgetPlan(monthly: 900)
        EventLog.setBudget(sharedPlan, on: t)
        XCTAssertEqual(t.effectivePlan(profilePlans: plans), sharedPlan)

        t.budgetJSON = "{broken"
        XCTAssertEqual(t.effectivePlan(profilePlans: plans), profilePlan)
    }

    func testNegativeCachedRatesAreIgnored() throws {
        UserDefaults.standard.set(try JSONEncoder().encode(["MXN": -10.0, "BAD": -1.0]), forKey: "rates")
        let fx = CurrencyStore()
        XCTAssertEqual(fx.rate(for: "MXN"), 18.5)
        XCTAssertFalse(fx.allCodes.contains("BAD"))
    }

    func testUnreadableBudgetEventDoesNotWipeValidTripBudget() throws {
        let tripID = UUID().uuidString
        let tripSnap = TripSnap(id: tripID, name: "Oaxaca", startDate: day(2025, 6, 1), endDate: day(2025, 6, 10), createdAt: day(2025, 5, 1))
        let validBudget = try JSONEncoder().encode(BudgetPlan(monthly: 1200))
        let initial = [
            SyncEvent(author: "phone-b", seq: 1, lamport: 1, scope: tripID, kind: .add, entity: "trip", entityID: tripID,
                      time: day(2025, 6, 1), authorName: "Friend", payload: try payload(tripSnap), person: "friend"),
            SyncEvent(author: "phone-b", seq: 2, lamport: 2, scope: tripID, kind: .update, entity: "budget", entityID: tripID,
                      time: day(2025, 6, 1), authorName: "Friend", payload: validBudget, person: "friend"),
        ]
        EventLog.apply(initial, zoneOwner: "friend", in: ctx)
        let t = try XCTUnwrap(ctx.fetch(FetchDescriptor<Trip>()).first)
        XCTAssertEqual(t.tripPlan?.monthly, 1200)

        let corruptBudget = SyncEvent(author: "phone-b", seq: 3, lamport: 5, scope: tripID, kind: .update, entity: "budget", entityID: tripID,
                                      time: day(2025, 6, 2), authorName: "Friend", payload: Data("{broken".utf8), person: "friend")
        EventLog.apply([corruptBudget], zoneOwner: "friend", in: ctx)
        XCTAssertEqual(t.tripPlan?.monthly, 1200)
    }

    func testApplyPlacesPropagatesUpdatedWikipediaTitles() throws {
        let tripID = UUID().uuidString
        let place = TripPlace(id: "p1", name: "Kyoto", detail: "Japan")
        let initial = TripSnap(id: tripID, name: "Japan", startDate: day(2025, 6, 1), endDate: day(2025, 6, 10), createdAt: day(2025, 5, 1),
                               places: [place])
        EventLog.apply([SyncEvent(author: "phone-b", seq: 1, lamport: 1, scope: tripID, kind: .add, entity: "trip", entityID: tripID,
                                  time: day(2025, 6, 1), authorName: "Friend", payload: try payload(initial), person: "friend")],
                       zoneOwner: "friend", in: ctx)
        let t = try XCTUnwrap(ctx.fetch(FetchDescriptor<Trip>()).first)
        XCTAssertNil(t.places.first?.wikiEN)

        var enriched = place
        enriched.wikiEN = "Kyoto"; enriched.wikiES = "Kioto"
        let updated = TripSnap(id: tripID, name: "Japan", startDate: day(2025, 6, 1), endDate: day(2025, 6, 10), createdAt: day(2025, 5, 1),
                               places: [enriched])
        EventLog.apply([SyncEvent(author: "phone-b", seq: 2, lamport: 2, scope: tripID, kind: .update, entity: "trip", entityID: tripID,
                                  time: day(2025, 6, 2), authorName: "Friend", payload: try payload(updated), person: "friend")],
                       zoneOwner: "friend", in: ctx)
        XCTAssertEqual(t.places.first?.wikiEN, "Kyoto")
        XCTAssertEqual(t.places.first?.wikiES, "Kioto")
    }

    func testDeleteProfileLeavesSharedTripsWithoutDeletingFriendsCopiesRemotely() throws {
        let t = trip(day(2025, 6, 1), day(2025, 6, 10), name: "Shared")
        let e = expense(50, on: day(2025, 6, 2))
        EventLog.startSharing(t)
        let scope = t.id.uuidString
        XCTAssertTrue(EventLog.events(scope: scope, in: ctx).contains { $0.entity == "expense" && $0.entityID == e.id.uuidString })

        EventLog.deleteProfile(profile, in: ctx)
        XCTAssertFalse(EventLog.events(scope: scope, in: ctx).contains { $0.entity == "expense" && $0.kind == .delete },
                       "leaving a shared trip before deleting a profile must not broadcast delete events to friends")
        XCTAssertTrue((try ctx.fetch(FetchDescriptor<Profile>())).isEmpty)
        XCTAssertTrue((try ctx.fetch(FetchDescriptor<Trip>())).isEmpty)
    }
}
