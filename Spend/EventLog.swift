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
    var person: String = ""

    init(_ e: SyncEvent) {
        author = e.author; seq = e.seq; lamport = e.lamport; scope = e.scope
        kind = e.kind.rawValue; entityKind = e.entity; entityID = e.entityID
        time = e.time; authorName = e.authorName; payload = e.payload; person = e.person
    }

    init(author: String, seq: Int, lamport: Int, scope: String?, kind: SyncEvent.Kind, entity: String, entityID: String,
         time: Date, authorName: String, payload: Data?, person: String = "") {
        self.author = author; self.seq = seq; self.lamport = lamport; self.scope = scope
        self.kind = kind.rawValue; self.entityKind = entity; self.entityID = entityID
        self.time = time; self.authorName = authorName; self.payload = payload; self.person = person
    }

    /// The wire form; nil for history-only entries.
    var wire: SyncEvent? {
        guard let scope, let k = SyncEvent.Kind(rawValue: kind) else { return nil }
        return SyncEvent(author: author, seq: seq, lamport: lamport, scope: scope, kind: k, entity: entityKind,
                         entityID: entityID, time: time, authorName: authorName, payload: payload, person: person)
    }
}

extension Notification.Name {
    /// Posted with the `SyncEvent` after a shared-trip change is recorded, so a connected friend gets it right away.
    static let friendWentOver = Notification.Name("friendWentOver")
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

    /// Who we are to friends: our iCloud user once known (set by `CloudSync`), else this phone's id.
    static var personID: String {
        get { defaults.string(forKey: "personID") ?? deviceID }
        set { defaults.set(newValue, forKey: "personID") }
    }

    /// What friends see next to our expenses: the name set under Settings, else the active profile's name.
    static func displayName(in ctx: ModelContext? = nil) -> String {
        let set = defaults.string(forKey: "shareName")?.trimmingCharacters(in: .whitespaces) ?? ""
        if !set.isEmpty { return set }
        let profiles = ((try? ctx?.fetch(FetchDescriptor<Profile>(sortBy: [SortDescriptor(\.createdAt)]))) ?? nil) ?? []
        return profiles.active(defaults.string(forKey: "activeProfile") ?? "")?.name ?? ""
    }

    /// Names iCloud gave us for the people on shared trips, by person id. Filled in by `CloudSync.refreshNames`.
    static var personNames: [String: String] {
        get { (defaults.string(forKey: "personNames")?.data(using: .utf8)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:] }
        set { defaults.set((try? JSONEncoder().encode(newValue)).flatMap { String(data: $0, encoding: .utf8) }, forKey: "personNames") }
    }

    /// What to call someone: the name they typed, else the name iCloud has for them, else "Someone".
    static func name(for person: String, stored: String?) -> String {
        if let stored, !stored.isEmpty { return stored }
        return personNames[person] ?? tr("Someone")
    }

    /// The other people who have taken part in a shared trip, by the names they gave.
    static func people(in trip: Trip) -> [String] {
        guard let ctx = trip.modelContext else { return [] }
        var latest: [String: SyncEvent] = [:]
        for e in events(scope: trip.id.uuidString, in: ctx) where e.person != personID && e.author != deviceID {
            if latest[e.person].map({ SyncCore.isNewer(e, than: $0) }) ?? true { latest[e.person] = e }
        }
        return latest.values.map { name(for: $0.person, stored: $0.authorName) }.sorted()
    }

    /// "Shared with Sam" / "Shared by Sam", or nil when the trip is private.
    static func sharingLabel(_ trip: Trip) -> String? {
        guard trip.isShared else { return nil }
        let names = people(in: trip)
        if trip.cloudRole == "participant" {
            let typed = trip.modelContext.flatMap { ctx in
                events(scope: trip.id.uuidString, in: ctx).filter { $0.entity == "trip" && $0.person != personID }
                    .min { $0.lamport < $1.lamport }?.authorName
            }
            let owner = name(for: trip.cloudZoneOwner, stored: typed)
            return owner == tr("Someone") ? tr("Shared with you") : tr("Shared by %@", owner)
        }
        return names.isEmpty ? tr("Shared") : tr("Shared with %@", names.joined(separator: ", "))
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
        guard let t = e.owner, t.isShared else { return nil }
        return t.id.uuidString
    }

    // MARK: Recording

    @discardableResult
    private static func emit(_ ctx: ModelContext, scope: String?, kind: SyncEvent.Kind, entity: String, entityID: String,
                             payload: Data?, time: Date = Date(), quiet: Bool = false) -> ExpenseEvent {
        let c = nextCounters()
        let ev = ExpenseEvent(author: deviceID, seq: c.seq, lamport: c.lamport, scope: scope, kind: kind, entity: entity,
                              entityID: entityID, time: time, authorName: displayName(in: ctx), payload: payload, person: personID)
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
        if t.isShared, let ctx = t.modelContext {
            emit(ctx, scope: t.id.uuidString, kind: .update, entity: "trip", entityID: t.id.uuidString, payload: encode(snapshot(t)))
        }
        refreshScopes(t.profile)
    }

    /// When the name we go by changes (or is set for the first time), re-sends our expenses in shared trips so friends
    /// see it on everything we have already shared, not only on what we add from now on.
    static func announceNameIfChanged(_ profiles: [Profile]) {
        let name = displayName(in: profiles.first?.modelContext)
        guard !name.isEmpty, defaults.string(forKey: "announcedName") != name else { return }
        defaults.set(name, forKey: "announcedName")
        for p in profiles { for e in p.expenses where e.isMine && !e.isDeleted && scope(of: e) != nil { 
            guard let ctx = e.modelContext else { continue }
            emit(ctx, scope: scope(of: e), kind: .update, entity: "expense", entityID: e.id.uuidString, payload: encode(snapshot(e)))
        } }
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

    /// The monthly budget this phone has under Budget for the trip's profile.
    private static func profilePlan(of t: Trip) -> BudgetPlan? {
        let all = (defaults.string(forKey: "budgetPlans")?.data(using: .utf8)).flatMap { try? JSONDecoder().decode([String: BudgetPlan].self, from: $0) } ?? [:]
        return t.profile.flatMap { all[$0.id.uuidString] }
    }

    /// Saves a new budget on a trip and, if the trip is shared, tells everyone on it.
    static func setBudget(_ plan: BudgetPlan, on t: Trip) {
        t.budgetJSON = (try? JSONEncoder().encode(plan)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        publishBudget(t)
    }

    static func publishBudget(_ t: Trip) {
        guard t.isShared, let ctx = t.modelContext, !t.budgetJSON.isEmpty else { return }
        emit(ctx, scope: t.id.uuidString, kind: .update, entity: "budget", entityID: t.id.uuidString,
             payload: t.budgetJSON.data(using: .utf8))
    }

    // MARK: Weeks closed over budget

    /// A friend's over-budget week that has not been shown to us yet.
    struct PendingOver: Codable, Hashable {
        var scope: String
        var person: String
        var name: String
        var over: Double
        var from: Date
        var to: Date
    }

    static var pendingOver: [PendingOver] {
        get { (defaults.string(forKey: "pendingOver")?.data(using: .utf8)).flatMap { try? JSONDecoder().decode([PendingOver].self, from: $0) } ?? [] }
        set { defaults.set((try? JSONEncoder().encode(newValue)).flatMap { String(data: $0, encoding: .utf8) }, forKey: "pendingOver") }
    }

    /// Takes the oldest unseen over-budget week of a friend, if there is one.
    static func popPendingOver() -> PendingOver? {
        var all = pendingOver
        guard !all.isEmpty else { return nil }
        let first = all.removeFirst()
        pendingOver = all
        return first
    }

    /// Tells everyone on a shared trip that we closed a week over budget.
    static func announceWeekClose(_ t: Trip, from: Date, to: Date, over: Double) {
        guard t.isShared, over > 0, let ctx = t.modelContext else { return }
        let scope = t.id.uuidString
        let day = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: from))
        let id = "\(scope)|\(day)|\(personID)"
        let again = events(scope: scope, in: ctx).contains { $0.entity == "weekClose" && $0.entityID == id }
        emit(ctx, scope: scope, kind: again ? .update : .add, entity: "weekClose", entityID: id,
             payload: encode(WeekCloseSnap(from: from, to: to, over: over)))
    }

    /// Every week closed over budget on a trip, newest first, by whom.
    static func weeksOver(in t: Trip) -> [(who: String, mine: Bool, snap: WeekCloseSnap)] {
        guard let ctx = t.modelContext else { return [] }
        let all = events(scope: t.id.uuidString, in: ctx).filter { $0.entity == "weekClose" }
        return Dictionary(grouping: all, by: \.entityID).values.compactMap { group in
            guard let win = SyncCore.winner(group), let snap = win.payload.flatMap({ decode(WeekCloseSnap.self, from: $0) }) else { return nil }
            return (name(for: win.person, stored: win.authorName), win.person == personID, snap)
        }.sorted { $0.snap.from > $1.snap.from }
    }

    /// Trips we own and have already shared get the budget we had, so friends see it without us touching anything.
    static func seedBudgets(_ ctx: ModelContext) {
        for t in ((try? ctx.fetch(FetchDescriptor<Trip>())) ?? []) where t.cloudRole == "owner" && t.budgetJSON.isEmpty {
            guard let plan = profilePlan(of: t), !plan.isEmpty else { continue }
            setBudget(plan, on: t)
        }
    }

    /// The trip was just shared through iCloud by us: publish it and everything in it.
    static func startSharing(_ t: Trip) {
        guard let ctx = t.modelContext else { return }
        if t.cloudRole.isEmpty { t.cloudRole = "owner" }
        if t.budgetJSON.isEmpty, let plan = profilePlan(of: t), !plan.isEmpty {
            t.budgetJSON = (try? JSONEncoder().encode(plan)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        }
        try? ctx.save()
        CloudSync.shared.prepareZone(for: t)
        tripSaved(t)
        publishBudget(t)
    }

    /// Stop sharing a trip, keeping our expenses. Entries made afterwards are history only, and a friend keeps what we
    /// already sent.
    static func leave(_ t: Trip) {
        guard let ctx = t.modelContext, t.isShared else { return }
        let scope = t.id.uuidString
        CloudSync.shared.stopSharing(tripID: scope, role: t.cloudRole, zoneOwner: t.cloudZoneOwner)
        t.cloudRole = ""
        t.cloudZoneOwner = ""
        for e in (t.profile?.expenses ?? []) where e.isMine {
            if let prev = latest(entity: e.id.uuidString, in: ctx), prev.scope == scope, prev.kind != SyncEvent.Kind.delete.rawValue {
                emit(ctx, scope: nil, kind: .update, entity: "expense", entityID: e.id.uuidString, payload: encode(snapshot(e)))
            }
        }
    }

    /// Deletes a trip together with every expense that belongs to it. A shared trip is left first, so friends are not
    /// told to drop anything: their phones keep their own copies. Our expenses are deleted on this phone, with a local
    /// record of it; friends' expenses are copies and just go. Expenses that belong to an overlapping trip stay.
    static func deleteTrip(_ t: Trip, in ctx: ModelContext) {
        let profile = t.profile
        let members = t.members
        t.leaveShare(ctx)                       // unshares, and removes the friends' copies
        for e in members where !e.isDeleted && e.isMine { delete(e, in: ctx) }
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

    /// Stores events received from iCloud, then brings every trip they touch up to date. `zoneOwner` is the iCloud user
    /// whose zone they came from. Events are kept even if their trip has not arrived yet; the trip is created from its
    /// own event, and everything in it is re-evaluated whenever something in it changes. Returns how many were new.
    @discardableResult
    static func apply(_ incoming: [SyncEvent], zoneOwner: String, in ctx: ModelContext) -> Int {
        var taken = 0
        var scopes = Set<String>()
        var known: [String: Set<String>] = [:]
        var namedAt: [String: Int] = [:]
        var pokeOver = false
        for e in incoming where e.author != deviceID {
            if known[e.scope] == nil { known[e.scope] = Set(events(scope: e.scope, in: ctx).map(\.id)) }
            if known[e.scope]!.contains(e.id) { continue }
            known[e.scope]!.insert(e.id)
            ctx.insert(ExpenseEvent(e))
            taken += 1
            defaults.set(max(defaults.integer(forKey: "eventLamport"), e.lamport), forKey: "eventLamport")
            scopes.insert(e.scope)
            if e.entity == "weekClose", e.kind == .add, e.person != personID, e.time > Date().addingTimeInterval(-7 * 86400),
               let snap = e.payload.flatMap({ decode(WeekCloseSnap.self, from: $0) }) {
                pendingOver += [PendingOver(scope: e.scope, person: e.person, name: name(for: e.person, stored: e.authorName),
                                            over: snap.over, from: snap.from, to: snap.to)]
                pokeOver = true
            }
            // A name a person typed beats anything iCloud told us; the newest one wins.
            if !e.authorName.isEmpty, e.person != personID, namedAt[e.person, default: -1] < e.lamport {
                namedAt[e.person] = e.lamport
                var names = personNames; names[e.person] = e.authorName; personNames = names
            }
        }
        try? ctx.save()
        if pokeOver { NotificationCenter.default.post(name: .friendWentOver, object: nil) }
        for scope in scopes { resolve(scope: scope, zoneOwner: zoneOwner, in: ctx) }
        try? ctx.save()
        return taken
    }

    private static func resolve(scope: String, zoneOwner: String, in ctx: ModelContext) {
        let all = events(scope: scope, in: ctx)
        let tripEvents = all.filter { $0.entity == "trip" }
        var trip = ((try? ctx.fetch(FetchDescriptor<Trip>())) ?? []).first { $0.id.uuidString == scope }
        if trip == nil {
            // First news of a trip shared with us: build it from its own event. Until that event arrives, wait.
            guard let win = SyncCore.winner(tripEvents), let snap = win.payload.flatMap({ decode(TripSnap.self, from: $0) }),
                  let uuid = UUID(uuidString: scope) else { return }
            let t = Trip(name: snap.name, start: snap.startDate, end: snap.endDate)
            t.id = uuid
            t.createdAt = snap.createdAt
            t.cloudRole = "participant"
            t.cloudZoneOwner = zoneOwner
            let profiles = (try? ctx.fetch(FetchDescriptor<Profile>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
            t.profile = profiles.active(defaults.string(forKey: "activeProfile") ?? "")
            ctx.insert(t)
            try? ctx.save()
            trip = t
            refreshScopes(t.profile)       // our own expenses dated in the trip now belong to it, so they are shared too
        }
        guard let trip else { return }
        if let win = SyncCore.winner(tripEvents), win.author != deviceID { applyTrip(win, to: trip) }
        if let win = SyncCore.winner(all.filter { $0.entity == "budget" }), win.author != deviceID,
           let json = win.payload.flatMap({ String(data: $0, encoding: .utf8) }), trip.budgetJSON != json {
            trip.budgetJSON = json
        }
        for (_, group) in Dictionary(grouping: all.filter { $0.entity == "expense" }, by: \.entityID) {
            guard let win = SyncCore.winner(group), win.author != deviceID else { continue }
            applyExpense(win, trip: trip, in: ctx)
        }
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
            if let existing { ctx.delete(existing) }
            return
        }
        guard let snap = ev.payload.flatMap({ decode(ExpenseSnap.self, from: $0) }) else { return }
        let e = existing ?? Expense(amount: snap.amount, currency: snap.currency, rate: snap.rate, usdAmount: snap.usdAmount,
                                    category: snap.category, note: snap.note, date: snap.date)
        if existing == nil { e.id = uuid; ctx.insert(e) }
        e.amount = snap.amount; e.currency = snap.currency; e.rate = snap.rate; e.usdAmount = snap.usdAmount
        e.category = snap.category; e.note = snap.note; e.date = snap.date; e.spansTrip = snap.spansTrip
        e.profile = trip.profile
        e.allocations.forEach(ctx.delete)
        e.allocations = snap.allocations.map {
            let a = Allocation(monthStart: $0.monthStart, usd: $0.usd, date: $0.date)
            a.id = UUID(uuidString: $0.id) ?? UUID()
            return a
        }
        if ev.person == personID {
            // Ours, made on another phone of ours (or before a reinstall): it is simply ours again.
            e.authorID = nil; e.authorName = nil; e.sharedTripID = nil
        } else {
            e.repeatRule = nil; e.seriesID = nil
            e.authorID = ev.person; e.authorName = ev.authorName
            e.sharedTripID = trip.id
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
