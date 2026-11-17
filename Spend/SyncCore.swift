import Foundation

/// One thing a user did to an expense or a shared trip, as it travels between phones. Every phone numbers its own
/// events (`seq`) and stamps them with a Lamport clock (`lamport`). The payload is a full snapshot of the entity
/// after the change (nil for a delete), so a phone only ever needs the newest event per entity.
struct SyncEvent: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case add, update, delete }

    var author: String        // device UUID of the phone that did it
    var seq: Int              // per-author counter, starts at 1
    var lamport: Int
    var scope: String         // id of the shared trip this belongs to
    var kind: Kind
    var entity: String        // "expense" or "trip"
    var entityID: String
    var time: Date
    var authorName: String
    var payload: Data?
    /// The person (their iCloud user) behind the phone; falls back to the device id before iCloud is known. Decides
    /// whose expense something is, so a reinstall or a second phone of yours still counts as you.
    var person: String = ""

    var id: String { "\(author)#\(seq)" }
}


/// The merge rules, kept free of SwiftData so they can be exercised on their own.
///
/// - Events are immutable and travel as CloudKit records; CloudKit's change tokens tell each phone what it has not
///   fetched yet, and storing an event twice is harmless (events are identified by author and sequence number).
/// - Each entity resolves to its newest event by Lamport clock, ties broken by author id (a last-writer-wins register).
/// - A delete is an event like any other, so a delete cannot be undone by a late-arriving older edit.
enum SyncCore {
    static func isNewer(_ a: SyncEvent, than b: SyncEvent) -> Bool {
        a.lamport != b.lamport ? a.lamport > b.lamport : a.author > b.author
    }

    /// The event that decides the entity's current state.
    static func winner(_ events: [SyncEvent]) -> SyncEvent? {
        events.reduce(nil) { best, e in best.map { isNewer(e, than: $0) ? e : $0 } ?? e }
    }

    /// The Lamport clock value for a new local event.
    static func nextLamport(local: Int, seen: Int = 0) -> Int { max(local, seen) + 1 }
}

// MARK: - Snapshots

struct AllocationSnap: Codable, Hashable {
    var id: String
    var monthStart: Date
    var usd: Double
    var date: Date?
}

struct ExpenseSnap: Codable, Hashable {
    var id: String
    var amount: Double
    var currency: String
    var rate: Double
    var usdAmount: Double
    var category: String
    var note: String
    var date: Date
    var spansTrip: Bool
    var allocations: [AllocationSnap]
}

struct TripSnap: Codable, Hashable {
    var id: String
    var name: String
    var startDate: Date
    var endDate: Date?
    var createdAt: Date
    /// Where the trip goes. Nil from phones on builds before places existed, which must not wipe the list.
    var places: [TripPlace]? = nil
}

/// A place on a trip: a city, state or country, with its Wikipedia article titles once found.
struct TripPlace: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    /// The rest of the place's address, e.g. "Japan" for Kyoto or "Oregon, United States" for Portland.
    var detail: String
    var wikiEN: String? = nil
    var wikiES: String? = nil
}

/// A short passage of real history about one of a trip's places, in both languages, from Wikipedia.
struct PlaceHistory: Codable, Hashable {
    var place: String
    var en: String?
    var es: String?
    var urlEN: String?
    var urlES: String?
}

/// A week someone closed over budget on a shared trip.
struct WeekCloseSnap: Codable, Hashable {
    var from: Date
    var to: Date
    var over: Double
    /// The history passage told with this week's story. Nil when none could be fetched, or from older builds.
    var history: PlaceHistory? = nil
}
