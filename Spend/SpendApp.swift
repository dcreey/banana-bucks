import SwiftUI
import SwiftData
import CloudKit

@main struct SpendApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// The local store. With the iCloud entitlement, SwiftData would otherwise try to mirror the whole store to iCloud by
    /// itself (and refuse to open it, since the models are not built for that). Sharing goes through `CloudSync` instead.
    static let container: ModelContainer = {
        let schema = Schema([Expense.self, Allocation.self, Trip.self, Budget.self, ExpenseEvent.self, Profile.self])
        do { return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none)) }
        catch { fatalError("Could not open the local store: \(error)") }
    }()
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
        .modelContainer(Self.container)
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(CurrencyStore.self) private var fx
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @AppStorage("activeProfile") private var activeID = ""
    @State private var showDemoAdd = false
    @AppStorage("shareName") private var shareName = ""
    @State private var inviteName = ""

    var body: some View {
        TabView(selection: $tab) {
            BudgetView().tabItem { Label("Budget", systemImage: "target") }.tag(0)
            ExpensesView().tabItem { Label("Expenses", systemImage: "list.bullet") }.tag(1)
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(2)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { v in
            // The expense list has its own swipe (delete), so swiping between pages is off there.
            guard tab != 1, abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
            let next = tab + (v.translation.width < 0 ? 1 : -1)
            if (0...2).contains(next) { withAnimation { tab = next } }
        })
        .task { bootstrapProfiles(); RepeatEngine.run(ctx); await CloudSync.shared.start(ctx) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { RepeatEngine.run(ctx); Task { await CloudSync.shared.syncNow() } }
        }
        .onChange(of: CloudSync.shared.pendingInvite == nil) { _, none in
            if !none { inviteName = EventLog.displayName(in: ctx) }
        }
        .alert(tr("Join “%@”?", CloudSync.shared.pendingInvite?.share[CKShare.SystemFieldKey.title] as? String ?? ""),
               isPresented: Binding(get: { CloudSync.shared.pendingInvite != nil }, set: { if !$0 { CloudSync.shared.answerInvite(false) } })) {
            TextField("Your name", text: $inviteName)
            Button("Join") {
                let n = inviteName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { shareName = n }
                CloudSync.shared.answerInvite(true)
            }
            Button("Cancel", role: .cancel) { CloudSync.shared.answerInvite(false) }
        } message: {
            Text("Expenses of yours dated within the trip's days will be shared with the people on it, and theirs will show up here.")
        }
        #if DEBUG
        .sheet(isPresented: $showDemoAdd) { EntryView() }
        .task {
            // Screenshot helpers, driven by launch arguments (-demoSeed YES -demoTab 1 ...). Debug builds only.
            let d = UserDefaults.standard
            if d.bool(forKey: "demoSeed") { DemoData.seed(ctx, fx: fx) }
            activeID = d.string(forKey: "activeProfile") ?? activeID
            tab = d.integer(forKey: "demoTab")
            if let m = d.string(forKey: "demoBudget"), let v = Double(m) {      // a monthly budget for the active profile
                var all = (UserDefaults.standard.string(forKey: "budgetPlans")?.data(using: .utf8)).flatMap { try? JSONDecoder().decode([String: BudgetPlan].self, from: $0) } ?? [:]
                all[(try? ctx.fetch(FetchDescriptor<Profile>()))?.first?.id.uuidString ?? ""] = BudgetPlan(monthly: v, categories: [:])
                UserDefaults.standard.set((try? JSONEncoder().encode(all)).flatMap { String(data: $0, encoding: .utf8) }, forKey: "budgetPlans")
            }
            if let v = d.string(forKey: "demoPrepaid"), let usd = Double(v) { DemoData.addPrepaid(ctx, trip: "Oaxaca", usd: usd) }
            if let n = d.string(forKey: "demoDeleteTrip") { DemoData.deleteTrip(ctx, name: n) }
            if let n = d.string(forKey: "demoDeleteOwn") { DemoData.deleteOwn(ctx, note: n) }
            if d.bool(forKey: "demoInjectShare") { DemoData.injectSharedTrip(ctx) }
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
        if !profiles.contains(where: { $0.id.uuidString == activeID }) { activeID = first.id.uuidString }
    }
}
