#if DEBUG
import SwiftUI
import SwiftData

/// Sample data for App Store screenshots. Compiled into Debug builds only.
@MainActor enum DemoData {
    private static var done = false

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
