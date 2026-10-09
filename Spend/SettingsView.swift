import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(CurrencyStore.self) private var fx
    @State private var confirmDelete = false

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
