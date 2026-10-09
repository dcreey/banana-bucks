import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(CurrencyStore.self) private var fx
    @State private var confirmDelete = false
    @Query(sort: \Trip.createdAt, order: .reverse) private var trips: [Trip]

    var body: some View {
        NavigationStack {
            Form {
                Section("Currency") {
                    LabeledContent("Reporting currency", value: "USD")
                    LabeledContent("Exchange rates") {
                        Text(fx.updated.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Built-in estimates")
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
                }
                if !trips.isEmpty {
                    Section {
                        ForEach(trips) { t in
                            LabeledContent(t.name, value: "\(t.expenses.count) expenses")
                        }
                        .onDelete { $0.forEach { ctx.delete(trips[$0]) } }
                    } header: { Text("Trips") } footer: { Text("Swipe to delete a trip. Its expenses are kept.") }
                }
                Section {
                    Button("Delete all expenses", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Everything is stored on this device only. Rates come from open.er-api.com and are cached, so adding expenses works offline.")
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Delete every expense?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete all", role: .destructive) { try? ctx.delete(model: Expense.self) }
            }
        }
    }
}
