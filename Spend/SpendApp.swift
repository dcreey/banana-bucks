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
    var body: some View {
        TabView {
            OverviewView().tabItem { Label("Overview", systemImage: "chart.pie") }
            ExpensesView().tabItem { Label("Expenses", systemImage: "list.bullet") }
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}
