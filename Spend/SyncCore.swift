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

    var id: String { "\(author)#\(seq)" }
}

/// Highest event number seen per author.
typealias VersionVector = [String: Int]

/// The merge rules, kept free of SwiftData so they can be exercised on their own.
///
/// - Version vectors tell two phones which events the other is missing (the same idea Dynamo and Riak use).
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

    static func vector(of events: [SyncEvent]) -> VersionVector {
        events.reduce(into: [:]) { $0[$1.author] = max($0[$1.author] ?? 0, $1.seq) }
    }

    /// What `events` holds that a phone with `vector` has not seen, oldest first per author.
    static func missing(_ events: [SyncEvent], given vector: VersionVector) -> [SyncEvent] {
        events.filter { $0.seq > (vector[$0.author] ?? 0) }
            .sorted { $0.author != $1.author ? $0.author < $1.author : $0.seq < $1.seq }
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
}

// MARK: - Wire protocol

/// Messages two phones exchange over the peer-to-peer session.
enum SyncMessage: Codable {
    case hello(deviceID: String, name: String)
    case offer(TripSnap)
    case offerReply(tripID: String, accepted: Bool)
    case vectors([String: VersionVector])      // per shared trip: what I already have
    case events([SyncEvent])
}
