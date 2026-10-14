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
        let oaxaca = Trip(name: "Oaxaca"), lisboa = Trip(name: "Lisboa")
        lisboa.profile = profile; oaxaca.profile = profile
        ctx.insert(lisboa); ctx.insert(oaxaca)

        // (days ago, amount, currency, category, note es, note en, trip, months)
        let rows: [(Int, Double, String, String, String, String, Trip?, Int)] = [
            (0, 180, "MXN", "Food & Drink", "Tacos al pastor", "Al pastor tacos", oaxaca, 1),
            (1, 1450, "MXN", "Food & Drink", "Cena en Casa Oaxaca", "Dinner at Casa Oaxaca", oaxaca, 1),
            (2, 5400, "MXN", "Lodging", "Hotel, 3 noches", "Hotel, 3 nights", oaxaca, 1),
            (2, 1350, "MXN", "Shopping", "Artesanías", "Handicrafts", oaxaca, 1),
            (3, 2980, "MXN", "Flights", "Vuelo CDMX–Oaxaca", "Flight CDMX–Oaxaca", oaxaca, 1),
            (3, 95, "MXN", "Food & Drink", "Café", "Coffee", nil, 1),
            (4, 842, "MXN", "Groceries", "Mercado", "Market", nil, 1),
            (5, 210, "MXN", "Transportation", "Uber", "Uber", nil, 1),
            (5, 620, "MXN", "Food & Drink", "Brunch", "Brunch", nil, 1),
            (6, 1100, "MXN", "Entertainment", "Concierto", "Concert", nil, 1),
            (7, 1260, "MXN", "Groceries", "Supermercado", "Supermarket", nil, 1),
            (8, 900, "MXN", "Transportation", "Gasolina", "Gas", nil, 1),
            (8, 64.99, "USD", "US Expenses", "Amazon", "Amazon", nil, 1),
            (9, 11.99, "USD", "US Expenses", "Spotify", "Spotify", nil, 1),
            (1, 780, "USD", "Flights", "Vuelo a Lisboa", "Flight to Lisbon", lisboa, 3),
            (4, 240, "EUR", "Lodging", "Reserva en Lisboa", "Lisbon booking", lisboa, 1),
        ]
        for r in rows {
            let date = Calendar.current.date(byAdding: .day, value: -r.0, to: Date()) ?? Date()
            let rate = fx.rate(for: r.2)
            let usd = ((r.1 / rate) * 100).rounded() / 100
            let e = Expense(amount: r.1, currency: r.2, rate: rate, usdAmount: usd,
                            category: r.3, note: es ? r.4 : r.5, date: date)
            ctx.insert(e)
            e.profile = profile
            e.trip = r.6
            for (i, part) in Allocator.split(usd, into: r.7).enumerated() {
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
