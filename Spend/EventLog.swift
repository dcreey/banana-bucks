import Foundation
import SwiftData

/// One entry of the local history of expense changes. Every add, edit and delete the user makes is written here, and
/// the entries that belong to a shared trip (`scope`) are what gets exchanged with friends.
@Model final class ExpenseEvent {
    var author: String = ""
    var seq: Int = 0
    var lamport: Int = 0
    /// The shared trip this belongs to; nil while the expense is not in a shared trip (kept for the history only).
    var scope: String?
    var kind: String = SyncEvent.Kind.add.rawValue
    /// "expense" or "trip". (Not `entity`: Core Data already has a property by that name.)
    var entityKind: String = "expense"
    var entityID: String = ""
    var time: Date = Date()
    var authorName: String = ""
    var payload: Data?

    init(_ e: SyncEvent) {
        author = e.author; seq = e.seq; lamport = e.lamport; scope = e.scope
        kind = e.kind.rawValue; entityKind = e.entity; entityID = e.entityID
        time = e.time; authorName = e.authorName; payload = e.payload
    }

    init(author: String, seq: Int, lamport: Int, scope: String?, kind: SyncEvent.Kind, entity: String, entityID: String,
         time: Date, authorName: String, payload: Data?) {
        self.author = author; self.seq = seq; self.lamport = lamport; self.scope = scope
        self.kind = kind.rawValue; self.entityKind = entity; self.entityID = entityID
        self.time = time; self.authorName = authorName; self.payload = payload
    }

    /// The wire form; nil for history-only entries.
    var wire: SyncEvent? {
        guard let scope, let k = SyncEvent.Kind(rawValue: kind) else { return nil }
        return SyncEvent(author: author, seq: seq, lamport: lamport, scope: scope, kind: k, entity: entityKind,
                         entityID: entityID, time: time, authorName: authorName, payload: payload)
    }
}

extension Notification.Name {
    /// Posted with the `SyncEvent` after a shared-trip change is recorded, so a connected friend gets it right away.
    static let syncEventRecorded = Notification.Name("syncEventRecorded")
}

/// Records what the user does to expenses and shared trips, and applies what friends did to theirs.
@MainActor enum EventLog {
    private static let defaults = UserDefaults.standard

    /// Stable id of this phone's copy of the app.
    static var deviceID: String {
        if let id = defaults.string(forKey: "deviceID") { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: "deviceID")
        return id
    }

    /// What friends see next to our expenses.
    static var displayName: String {
        get { defaults.string(forKey: "shareName") ?? "" }
        set { defaults.set(newValue, forKey: "shareName") }
    }

    private static func nextCounters(seen: Int = 0) -> (seq: Int, lamport: Int) {
        let seq = defaults.integer(forKey: "eventSeq") + 1
        let lamport = SyncCore.nextLamport(local: defaults.integer(forKey: "eventLamport"), seen: seen)
        defaults.set(seq, forKey: "eventSeq")
        defaults.set(lamport, forKey: "eventLamport")
        return (seq, lamport)
    }

    private static func encode<T: Encodable>(_ v: T) -> Data? {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        enc.outputFormatting = .sortedKeys
        return try? enc.encode(v)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(type, from: data)
    }

    // MARK: Snapshots

    static func snapshot(_ e: Expense) -> ExpenseSnap {
        ExpenseSnap(id: e.id.uuidString, amount: e.amount, currency: e.currency, rate: e.rate, usdAmount: e.usdAmount,
                    category: e.category, note: e.note, date: e.date, spansTrip: e.spansTrip,
                    allocations: e.allocations.map { AllocationSnap(id: $0.id.uuidString, monthStart: $0.monthStart, usd: $0.usd, date: $0.date) })
    }

    static func snapshot(_ t: Trip) -> TripSnap {
        TripSnap(id: t.id.uuidString, name: t.name, startDate: t.start, endDate: t.endDate, createdAt: t.createdAt)
    }

    // MARK: Lookup

    private static func latest(entity id: String, in ctx: ModelContext) -> ExpenseEvent? {
        var d = FetchDescriptor<ExpenseEvent>(predicate: #Predicate { $0.entityID == id },
                                              sortBy: [SortDescriptor(\.lamport, order: .reverse), SortDescriptor(\.seq, order: .reverse)])
        d.fetchLimit = 1
        return (try? ctx.fetch(d))?.first
    }

    /// The scope a phone's own expense currently belongs to: its trip's id, if that trip is shared.
    private static func scope(of e: Expense) -> String? {
        guard let t = e.owner, !t.sharedWith.isEmpty else { return nil }
        return t.id.uuidString
    }

    // MARK: Recording

    @discardableResult
    private static func emit(_ ctx: ModelContext, scope: String?, kind: SyncEvent.Kind, entity: String, entityID: String,
                             payload: Data?, time: Date = Date(), quiet: Bool = false) -> ExpenseEvent {
        let c = nextCounters()
        let ev = ExpenseEvent(author: deviceID, seq: c.seq, lamport: c.lamport, scope: scope, kind: kind, entity: entity,
                              entityID: entityID, time: time, authorName: displayName, payload: payload)
        ctx.insert(ev)
        guard !quiet else { return ev }
        try? ctx.save()
        if let wire = ev.wire { NotificationCenter.default.post(name: .syncEventRecorded, object: wire) }
        return ev
    }

    /// Call after an expense of ours was created or changed.
    static func recordSaved(_ e: Expense) {
        guard e.isMine, let ctx = e.modelContext else { return }
        let id = e.id.uuidString, now = scope(of: e), prev = latest(entity: id, in: ctx)
        let prevScope = prev.flatMap { $0.kind == SyncEvent.Kind.delete.rawValue ? nil : $0.scope }
        // Moved out of a shared trip: tell the friends it is gone from there.
        if let prevScope, prevScope != now {
            emit(ctx, scope: prevScope, kind: .delete, entity: "expense", entityID: id, payload: nil)
        }
        let kind: SyncEvent.Kind = (prev == nil || prevScope != now || prev?.kind == SyncEvent.Kind.delete.rawValue) ? .add : .update
        emit(ctx, scope: now, kind: kind, entity: "expense", entityID: id, payload: encode(snapshot(e)))
    }

    /// Call before deleting an expense of ours.
    static func recordDeleted(_ e: Expense) {
        guard e.isMine, let ctx = e.modelContext else { return }
        let id = e.id.uuidString
        let prev = latest(entity: id, in: ctx)
        let scope = prev.flatMap { $0.kind == SyncEvent.Kind.delete.rawValue ? nil : $0.scope }
        emit(ctx, scope: scope, kind: .delete, entity: "expense", entityID: id, payload: nil)
    }

    /// Deletes our own expense, leaving a record of it, or just removes a friend's copy.
    static func delete(_ e: Expense, in ctx: ModelContext) {
        recordDeleted(e)
        ctx.delete(e)
    }

    /// Call after a trip was saved: shares its new details with friends, and re-files every expense, because trips are
    /// found by date and a changed or new trip can pull expenses in or push them out of a shared one.
    static func tripSaved(_ t: Trip) {
        if !t.sharedWith.isEmpty, let ctx = t.modelContext {
            emit(ctx, scope: t.id.uuidString, kind: .update, entity: "trip", entityID: t.id.uuidString, payload: encode(snapshot(t)))
        }
        refreshScopes(t.profile)
    }

    /// Emits the add/delete events for expenses whose shared trip changed.
    static func refreshScopes(_ profile: Profile?) {
        guard let profile else { return }
        for e in profile.expenses where e.isMine && !e.isDeleted {
            guard let ctx = e.modelContext else { continue }
            let now = scope(of: e)
            let prev = latest(entity: e.id.uuidString, in: ctx)
            let prevScope = prev.flatMap { $0.kind == SyncEvent.Kind.delete.rawValue ? nil : $0.scope }
            if prevScope != now { recordSaved(e) }
        }
    }

    /// A friend accepted our offer: start sharing, and publish the trip and everything in it.
    static func startSharing(_ t: Trip, with device: String) {
        guard let ctx = t.modelContext else { return }
        if !t.sharedWith.contains(device) { t.sharedWith.append(device) }
        try? ctx.save()
        tripSaved(t)
    }

    /// Stop sharing a trip, keeping our expenses but not telling friends to remove them. Later events for them are
    /// history only, so a friend's copy of the trip keeps what we already sent.
    static func leave(_ t: Trip) {
        guard let ctx = t.modelContext, !t.sharedWith.isEmpty else { return }
        let scope = t.id.uuidString
        t.sharedWith = []
        for e in (t.profile?.expenses ?? []) where e.isMine {
            if let prev = latest(entity: e.id.uuidString, in: ctx), prev.scope == scope, prev.kind != SyncEvent.Kind.delete.rawValue {
                emit(ctx, scope: nil, kind: .update, entity: "expense", entityID: e.id.uuidString, payload: encode(snapshot(e)))
            }
        }
    }

    /// Deletes a trip the way the app always has (its expenses stay), leaving any share without telling friends to
    /// drop our expenses, and re-filing expenses that now belong to a different trip.
    static func deleteTrip(_ t: Trip, in ctx: ModelContext) {
        let profile = t.profile
        t.leaveShare(ctx)
        t.detachSpreadExpenses()
        ctx.delete(t)
        try? ctx.save()
        refreshScopes(profile)
    }

    // MARK: Sync

    /// Events of one shared trip, for building a version vector or answering one.
    static func events(scope: String, in ctx: ModelContext) -> [SyncEvent] {
        let d = FetchDescriptor<ExpenseEvent>(predicate: #Predicate { $0.scope == scope })
        return ((try? ctx.fetch(d)) ?? []).compactMap(\.wire)
    }

    /// Applies events received from a friend: stores them, then brings each affected entity to its newest state.
    /// Returns how many new events were taken in.
    @discardableResult
    static func apply(_ incoming: [SyncEvent], in ctx: ModelContext) -> Int {
        let trips = (try? ctx.fetch(FetchDescriptor<Trip>())) ?? []
        var taken = 0
        var touched: [(entity: String, id: String, scope: String)] = []
        var seen = Set<String>()
        var known = Set<String>()
        for e in incoming where e.author != deviceID {
            guard let trip = trips.first(where: { $0.id.uuidString == e.scope }), !trip.sharedWith.isEmpty else { continue }
            if !seen.contains(e.scope) {
                seen.insert(e.scope)
                for old in events(scope: e.scope, in: ctx) { known.insert(old.id) }
            }
            if known.contains(e.id) { continue }
            known.insert(e.id)
            ctx.insert(ExpenseEvent(e))
            taken += 1
            let counters = defaults.integer(forKey: "eventLamport")
            defaults.set(max(counters, e.lamport), forKey: "eventLamport")
            if !touched.contains(where: { $0.id == e.entityID }) { touched.append((e.entity, e.entityID, e.scope)) }
        }
        try? ctx.save()
        for t in touched {
            let all = events(scope: t.scope, in: ctx).filter { $0.entityID == t.id }
            guard let win = SyncCore.winner(all), win.author != deviceID,
                  let trip = trips.first(where: { $0.id.uuidString == t.scope }) else { continue }
            if t.entity == "trip" { applyTrip(win, to: trip) } else { applyExpense(win, trip: trip, in: ctx) }
        }
        try? ctx.save()
        return taken
    }

    private static func applyTrip(_ ev: SyncEvent, to trip: Trip) {
        guard let snap = ev.payload.flatMap({ decode(TripSnap.self, from: $0) }) else { return }
        trip.name = snap.name
        trip.startDate = Calendar.current.startOfDay(for: snap.startDate)
        trip.endDate = snap.endDate.map { Calendar.current.startOfDay(for: $0) }
    }

    private static func applyExpense(_ ev: SyncEvent, trip: Trip, in ctx: ModelContext) {
        guard let uuid = UUID(uuidString: ev.entityID) else { return }
        let existing = ((try? ctx.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.id == uuid }))) ?? []).first
        if ev.kind == .delete {
            if let existing, !existing.isMine { ctx.delete(existing) }
            return
        }
        guard let snap = ev.payload.flatMap({ decode(ExpenseSnap.self, from: $0) }) else { return }
        if let existing, existing.isMine { return }          // never overwrite our own
        let e = existing ?? Expense(amount: snap.amount, currency: snap.currency, rate: snap.rate, usdAmount: snap.usdAmount,
                                    category: snap.category, note: snap.note, date: snap.date)
        if existing == nil { e.id = uuid; ctx.insert(e) }
        e.amount = snap.amount; e.currency = snap.currency; e.rate = snap.rate; e.usdAmount = snap.usdAmount
        e.category = snap.category; e.note = snap.note; e.date = snap.date; e.spansTrip = snap.spansTrip
        e.repeatRule = nil; e.seriesID = nil
        e.authorID = ev.author; e.authorName = ev.authorName
        e.sharedTripID = trip.id
        e.profile = trip.profile
        e.allocations.forEach(ctx.delete)
        e.allocations = snap.allocations.map {
            let a = Allocation(monthStart: $0.monthStart, usd: $0.usd, date: $0.date)
            a.id = UUID(uuidString: $0.id) ?? UUID()
            return a
        }
    }

    // MARK: Housekeeping

    /// For people who tracked expenses before the history existed: writes an "add" for each expense that has no
    /// events yet, so the history starts complete. Safe to run again; it only fills in what is missing.
    static func backfill(_ ctx: ModelContext) {
        let logged = Set(((try? ctx.fetch(FetchDescriptor<ExpenseEvent>())) ?? []).filter { $0.entityKind == "expense" }.map(\.entityID))
        let now = Date()
        var any = false
        for e in (try? ctx.fetch(FetchDescriptor<Expense>())) ?? [] where e.isMine && !logged.contains(e.id.uuidString) {
            emit(ctx, scope: scope(of: e), kind: .add, entity: "expense", entityID: e.id.uuidString,
                 payload: encode(snapshot(e)), time: min(e.date, now), quiet: true)
            any = true
        }
        if any { try? ctx.save() }
    }

    /// Gives every entity its own id. Rows that existed before ids were added all share the default one.
    static func ensureUniqueIDs(_ ctx: ModelContext) {
        func fix<T: PersistentModel>(_ type: T.Type, _ id: ReferenceWritableKeyPath<T, UUID>) {
            var seen = Set<UUID>()
            for m in (try? ctx.fetch(FetchDescriptor<T>())) ?? [] {
                if !seen.insert(m[keyPath: id]).inserted {
                    m[keyPath: id] = UUID()
                    seen.insert(m[keyPath: id])
                }
            }
        }
        fix(Expense.self, \.id); fix(Trip.self, \.id); fix(Allocation.self, \.id); fix(Budget.self, \.id)
    }
}
