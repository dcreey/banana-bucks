import SwiftUI
import SwiftData

@main struct SpendApp: App {
    @State private var fx = CurrencyStore()
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(fx)
                .environment(\.locale, Locale(identifier: language))
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .task { await fx.refreshIfStale() }
        }
        .modelContainer(for: [Expense.self, Allocation.self, Trip.self, Budget.self, ExpenseEvent.self])
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(CurrencyStore.self) private var fx
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @AppStorage("activeProfile") private var activeID = ""
    @State private var showDemoAdd = false

    var body: some View {
        TabView(selection: $tab) {
            OverviewView().tabItem { Label("Overview", systemImage: "chart.pie") }.tag(0)
            ExpensesView().tabItem { Label("Expenses", systemImage: "list.bullet") }.tag(1)
            BudgetView().tabItem { Label("Budget", systemImage: "target") }.tag(2)
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
            let next = tab + (v.translation.width < 0 ? 1 : -1)
            if (0...3).contains(next) { withAnimation { tab = next } }
        })
        .task { bootstrapProfiles(); RepeatEngine.run(ctx) }
        .onChange(of: scenePhase) { _, phase in if phase == .active { RepeatEngine.run(ctx) } }
        #if DEBUG
        .sheet(isPresented: $showDemoAdd) { EntryView() }
        .task {
            // Screenshot helpers, driven by launch arguments (-demoSeed YES -demoTab 1 ...). Debug builds only.
            let d = UserDefaults.standard
            if d.bool(forKey: "demoSeed") { DemoData.seed(ctx, fx: fx) }
            activeID = d.string(forKey: "activeProfile") ?? activeID
            tab = d.integer(forKey: "demoTab")
            if let note = d.string(forKey: "demoOwnExpense") {      // an expense of our own inside the first trip, for sync tests
                let trips = (try? ctx.fetch(FetchDescriptor<Trip>())) ?? []
                if let t = trips.first(where: { $0.contains(Date()) }) ?? trips.first {
                    let e = Expense(amount: 99, currency: "USD", rate: 1, usdAmount: 99, category: "Food & Drink", note: note, date: max(t.start, min(Date(), t.lastDay)))
                    ctx.insert(e); e.profile = t.profile
                    e.allocations.append(Allocation(monthStart: e.date.monthStart, usd: 99, date: e.date))
                    try? ctx.save(); EventLog.recordSaved(e)
                }
            }
            if d.bool(forKey: "autoAccept") { SyncManager.shared.start(name: d.string(forKey: "shareName") ?? "Sam") }
            if d.bool(forKey: "demoAdd") {
                try? await Task.sleep(nanoseconds: 600_000_000)
                showDemoAdd = true
            }
        }
        #endif
    }

    /// Makes sure a profile exists, adopts expenses/trips saved before profiles existed, and picks a valid active one.
    private func bootstrapProfiles() {
        let profiles = (try? ctx.fetch(FetchDescriptor<Profile>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let first = profiles.first ?? { let p = Profile(name: tr("Personal")); ctx.insert(p); return p }()
        for e in (try? ctx.fetch(FetchDescriptor<Expense>())) ?? [] where e.profile == nil { e.profile = first }
        for t in (try? ctx.fetch(FetchDescriptor<Trip>())) ?? [] {
            if t.profile == nil { t.profile = first }
            if t.startDate == nil {
                // Trips from before dates existed: span the expenses that were tagged to them.
                let dates = t.expenses.map(\.date)
                t.startDate = Calendar.current.startOfDay(for: dates.min() ?? t.createdAt)
                t.endDate = Calendar.current.startOfDay(for: dates.max() ?? t.createdAt)
            }
        }
        EventLog.ensureUniqueIDs(ctx)
        try? ctx.save()
        EventLog.backfill(ctx)
        SyncManager.shared.configure(ctx)
        if !profiles.contains(where: { $0.id.uuidString == activeID }) { activeID = first.id.uuidString }
    }
}
