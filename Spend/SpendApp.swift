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
        .modelContainer(for: [Expense.self, Allocation.self, Trip.self])
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(CurrencyStore.self) private var fx
    @State private var tab = 0
    @State private var showDemoAdd = false

    var body: some View {
        TabView(selection: $tab) {
            OverviewView().tabItem { Label("Overview", systemImage: "chart.pie") }.tag(0)
            ExpensesView().tabItem { Label("Expenses", systemImage: "list.bullet") }.tag(1)
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(2)
        }
        #if DEBUG
        .sheet(isPresented: $showDemoAdd) { EntryView() }
        .task {
            // Screenshot helpers, driven by launch arguments (-demoSeed YES -demoTab 1 ...). Debug builds only.
            let d = UserDefaults.standard
            if d.bool(forKey: "demoSeed") { DemoData.seed(ctx, fx: fx) }
            tab = d.integer(forKey: "demoTab")
            if d.bool(forKey: "demoAdd") {
                try? await Task.sleep(nanoseconds: 600_000_000)
                showDemoAdd = true
            }
        }
        #endif
    }
}
