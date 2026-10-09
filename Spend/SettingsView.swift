import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(CurrencyStore.self) private var fx
    @State private var confirmDelete = false
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @Query(sort: \Trip.createdAt, order: .reverse) private var trips: [Trip]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Language", selection: $language) {
                        ForEach(AppLanguage.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                } header: { Text("Language").foregroundStyle(.white) }
                .listRowBackground(Theme.card)
                Section {
                    LabeledContent("Reporting currency", value: "USD")
                    LabeledContent("Exchange rates") {
                        Text(fx.updated.map { $0.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Lang.locale)) }
                             ?? tr("Built-in estimates"))
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await fx.refresh() }
                    } label: {
                        HStack {
                            Text("Refresh rates")
                            if fx.isRefreshing { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(fx.isRefreshing)
                } header: { Text("Currency").foregroundStyle(.white) }
                .listRowBackground(Theme.card)
                if !trips.isEmpty {
                    Section {
                        ForEach(trips) { t in
                            LabeledContent(t.name, value: t.expenses.count == 1 ? tr("1 expense") : tr("%lld expenses", t.expenses.count))
                        }
                        .onDelete { $0.forEach { ctx.delete(trips[$0]) } }
                        Text("Swipe to delete a trip. Its expenses are kept.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } header: { Text("Trips").foregroundStyle(.white) }
                    .listRowBackground(Theme.card)
                }
                Section {
                    Button("Delete all expenses", role: .destructive) { confirmDelete = true }
                    Text("Everything is stored on this device only. Rates come from open.er-api.com and are cached, so adding expenses works offline.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.deepGreen.opacity(0.92), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .confirmationDialog("Delete every expense?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete all", role: .destructive) { try? ctx.delete(model: Expense.self) }
            }
        }
    }
}
