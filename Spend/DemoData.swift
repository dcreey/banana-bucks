#if DEBUG
import SwiftUI
import SwiftData

/// Sample data for App Store screenshots. Compiled into Debug builds only.
@MainActor enum DemoData {
    private static var done = false

    /// Pretends a friend shared a trip through iCloud: feeds `EventLog.apply` their events, expense events first and the
    /// trip event last, the way a fetched batch can arrive.
    static func injectSharedTrip(_ ctx: ModelContext) {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        let trip = UUID().uuidString, friend = "FRIEND-DEVICE", day = { (n: Int) in Calendar.current.date(byAdding: .day, value: n, to: Date()) ?? Date() }
        func expense(_ note: String, _ usd: Double, _ date: Date) -> (id: String, data: Data?) {
            let id = UUID().uuidString
            let snap = ExpenseSnap(id: id, amount: usd, currency: "USD", rate: 1, usdAmount: usd, category: "Food & Drink", note: note,
                                   date: date, spansTrip: false, allocations: [AllocationSnap(id: UUID().uuidString, monthStart: date.monthStart, usd: usd, date: date)])
            return (id, try? enc.encode(snap))
        }
        func event(_ seq: Int, _ lamport: Int, _ kind: SyncEvent.Kind, _ entity: String, _ id: String, _ payload: Data?) -> SyncEvent {
            SyncEvent(author: friend, seq: seq, lamport: lamport, scope: trip, kind: kind, entity: entity, entityID: id,
                      time: Date(), authorName: UserDefaults.standard.bool(forKey: "demoNoName") ? "" : "Sam", payload: payload, person: "_sam")
        }
        let a = expense("Sam ramen", 18, day(0)), b = expense("Sam hostel", 40, day(-1)), c = expense("Sam taxi (deleted)", 9, day(0))
        let tripSnap = TripSnap(id: trip, name: "Kyoto", startDate: day(-3), endDate: day(3), createdAt: Date(),
                                places: [TripPlace(name: "Kyoto", detail: "Japan")])
        let ymd = { (d: Date) in let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
                    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) }
        var late: [SyncEvent] = []
        if UserDefaults.standard.bool(forKey: "demoLateName") {      // one later event that carries the name
            late = [SyncEvent(author: friend, seq: 6, lamport: 7, scope: trip, kind: .update, entity: "expense", entityID: a.id,
                              time: Date(), authorName: "Sam Late", payload: a.data, person: "_sam")]
        }
        let events = late + [
            event(4, 5, .delete, "expense", c.id, nil),
            event(2, 3, .add, "expense", b.id, b.data),
            event(3, 4, .add, "expense", c.id, c.data),
            event(1, 2, .add, "expense", a.id, a.data),
            event(5, 6, .update, "expense", a.id, a.data),
            event(0, 1, .update, "trip", trip, try? enc.encode(tripSnap)),
            event(6, 8, .update, "budget", trip, try? JSONEncoder().encode(BudgetPlan(monthly: 2000, categories: [:]))),
        ]
        EventLog.apply(events, zoneOwner: "_sam", in: ctx)
        EventLog.apply(events, zoneOwner: "_sam", in: ctx)      // delivered twice: nothing may change
        // Sam closes a week after we joined: it pops up. (Weeks closed before we joined only go in the book.)
        let close = SyncEvent(author: friend, seq: 7, lamport: 9, scope: trip, kind: .add, entity: "weekClose",
                              entityID: "\(trip)|\(ymd(day(-10)))", time: Date().addingTimeInterval(1), authorName: "Sam",
                              payload: try? enc.encode(WeekCloseSnap(from: day(-10), to: day(-4), over: 87.5,
                                  history: PlaceHistory(place: "Kyoto", en: "In 1467 the Ōnin War destroyed much of the city.",
                                                        es: "En 1467 la guerra de Ōnin destruyó gran parte de la ciudad.",
                                                        urlEN: "https://en.wikipedia.org/wiki/Kyoto", urlES: "https://es.wikipedia.org/wiki/Kioto"))),
                              person: "_sam")
        EventLog.apply([close], zoneOwner: "_sam", in: ctx)
        if UserDefaults.standard.bool(forKey: "demoICloudName") { EventLog.personNames = ["_sam": "Sam Rivera"] }
    }

    /// Deletes one of our own expenses the way the list does, for crash testing.
    static func deleteOwn(_ ctx: ModelContext, note: String) {
        let all = (try? ctx.fetch(FetchDescriptor<Expense>())) ?? []
        if let e = all.first(where: { $0.isMine && $0.note.hasPrefix(note) }) { EventLog.delete(e, in: ctx) }
    }

    static func deleteTrip(_ ctx: ModelContext, name: String) {
        if let t = ((try? ctx.fetch(FetchDescriptor<Trip>())) ?? []).first(where: { $0.name == name }) { EventLog.deleteTrip(t, in: ctx) }
    }

    /// A pre-paid expense spread across the whole of the named trip, for testing the hide-pre-paid setting.
    static func addPrepaid(_ ctx: ModelContext, trip name: String, usd: Double) {
        guard let t = ((try? ctx.fetch(FetchDescriptor<Trip>())) ?? []).first(where: { $0.name == name }) else { return }
        let e = Expense(amount: usd, currency: "USD", rate: 1, usdAmount: usd, category: "Lodging", note: "Hotel prepaid", date: t.start)
        ctx.insert(e); e.profile = t.profile; e.spansTrip = true; e.trip = t
        e.allocations.append(Allocation(monthStart: t.start.monthStart, usd: usd, date: t.start))
        try? ctx.save(); EventLog.recordSaved(e)
    }

    static func seed(_ ctx: ModelContext, fx: CurrencyStore) {
        guard !done else { return }
        done = true
        for e in (try? ctx.fetch(FetchDescriptor<Expense>())) ?? [] { ctx.delete(e) }
        for t in (try? ctx.fetch(FetchDescriptor<Trip>())) ?? [] { ctx.delete(t) }
        for p in (try? ctx.fetch(FetchDescriptor<Profile>())) ?? [] { ctx.delete(p) }
        let profile = Profile(name: "Personal")
        ctx.insert(profile)
        UserDefaults.standard.set(profile.id.uuidString, forKey: "activeProfile")
        try? ctx.save()
        let es = Lang.current == .es
        let day = { (n: Int) in Calendar.current.date(byAdding: .day, value: n, to: Date()) ?? Date() }
        let oaxaca = Trip(name: "Oaxaca", start: day(-3), end: day(3)), lisboa = Trip(name: "Lisboa", start: day(-16), end: day(-9))
        lisboa.profile = profile; oaxaca.profile = profile
        ctx.insert(lisboa); ctx.insert(oaxaca)

        // (days ago, amount, currency, category, note es, note en, months)
        let rows: [(Int, Double, String, String, String, String, Int)] = [
            (0, 180, "MXN", "Food & Drink", "Tacos al pastor", "Al pastor tacos", 1),
            (1, 1450, "MXN", "Food & Drink", "Cena en Casa Oaxaca", "Dinner at Casa Oaxaca", 1),
            (2, 5400, "MXN", "Lodging", "Hotel, 3 noches", "Hotel, 3 nights", 1),
            (2, 1350, "MXN", "Shopping", "Artesanías", "Handicrafts", 1),
            (3, 2980, "MXN", "Flights", "Vuelo CDMX–Oaxaca", "Flight CDMX–Oaxaca", 1),
            (3, 95, "MXN", "Food & Drink", "Café", "Coffee", 1),
            (4, 842, "MXN", "Groceries", "Mercado", "Market", 1),
            (5, 210, "MXN", "Transportation", "Uber", "Uber", 1),
            (5, 620, "MXN", "Food & Drink", "Brunch", "Brunch", 1),
            (6, 1100, "MXN", "Entertainment", "Concierto", "Concert", 1),
            (7, 1260, "MXN", "Groceries", "Supermercado", "Supermarket", 1),
            (8, 900, "MXN", "Transportation", "Gasolina", "Gas", 1),
            (8, 64.99, "USD", "US Expenses", "Amazon", "Amazon", 1),
            (9, 11.99, "USD", "US Expenses", "Spotify", "Spotify", 1),
            (14, 780, "USD", "Flights", "Vuelo a Lisboa", "Flight to Lisbon", 3),
            (12, 240, "EUR", "Lodging", "Reserva en Lisboa", "Lisbon booking", 1),
        ]
        for r in rows {
            let date = Calendar.current.date(byAdding: .day, value: -r.0, to: Date()) ?? Date()
            let rate = fx.rate(for: r.2)
            let usd = ((r.1 / rate) * 100).rounded() / 100
            let e = Expense(amount: r.1, currency: r.2, rate: rate, usdAmount: usd,
                            category: r.3, note: es ? r.4 : r.5, date: date)
            ctx.insert(e)
            e.profile = profile
            for (i, part) in Allocator.split(usd, into: r.6).enumerated() {
                e.allocations.append(Allocation(monthStart: date.monthStart.addingMonths(i), usd: part, date: date.addingMonths(i)))
            }
        }
        if UserDefaults.standard.bool(forKey: "demoProfile2") {
            let work = Profile(name: es ? "Trabajo" : "Work")
            ctx.insert(work)
            for (cat, amt, note) in [("Transportation", 45.0, "Uber"), ("Food & Drink", 32.5, es ? "Comida con el equipo" : "Team lunch"),
                                     ("Other", 120.0, es ? "Licencias de software" : "Software licenses")] {
                let e = Expense(amount: amt, currency: "USD", rate: 1, usdAmount: amt, category: cat, note: note, date: Date())
                ctx.insert(e)
                e.profile = work
                e.allocations.append(Allocation(monthStart: Date().monthStart, usd: amt, date: Date()))
            }
            UserDefaults.standard.set(work.id.uuidString, forKey: "activeProfile")
        }
        try? ctx.save()
        fx.noteUsed("MXN")
    }
}
#endif
