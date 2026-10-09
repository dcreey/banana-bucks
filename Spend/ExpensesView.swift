import SwiftUI
import SwiftData

struct ExpensesView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @State private var showAdd = false
    @State private var editing: Expense?
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    private var days: [(day: Date, items: [Expense])] {
        Dictionary(grouping: expenses) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, items: $0.value) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        NavigationStack {
            Group {
                if expenses.isEmpty {
                    ContentUnavailableView("No expenses yet", systemImage: "tray",
                                           description: Text("Tap + to add your first one."))
                } else {
                    List {
                        ForEach(days, id: \.day) { group in
                            Section(header: Text(title(group.day)).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(Capsule().fill(Theme.card))) {
                                ForEach(group.items) { e in
                                    Button { editing = e } label: { row(e) }.foregroundStyle(.primary)
                                }
                                .onDelete { idx in idx.forEach { ctx.delete(group.items[$0]) } }
                                .listRowBackground(Theme.card)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .contentMargins(.bottom, 80, for: .scrollContent)
            .navigationTitle("Expenses")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.deepGreen.opacity(0.92), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .overlay(alignment: .bottom) {
                Button { showAdd = true } label: {
                    Label("Add expense", systemImage: "plus")
                        .font(.headline).padding(.horizontal, 18).padding(.vertical, 14)
                        .background(Capsule().fill(Theme.teal))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                }
                .padding(16)
            }
            .sheet(isPresented: $showAdd) { EntryView() }
            .sheet(item: $editing) { EntryView(editing: $0) }
        }
    }

    private func title(_ day: Date) -> String {
        Calendar.current.isDateInToday(day) ? tr("Today")
            : Calendar.current.isDateInYesterday(day) ? tr("Yesterday")
            : day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(Lang.locale))
    }

    private func row(_ e: Expense) -> some View {
        let c = Categories.info(e.category)
        var sub = e.currency == "USD" ? "" : e.amount.formatted(.currency(code: e.currency))
        if let t = e.trip { sub += (sub.isEmpty ? "" : " · ") + t.name }
        if e.isSpread { sub += (sub.isEmpty ? "" : " · ") + tr("Spread over %lld months", e.allocations.count) }
        return HStack(spacing: 12) {
            Image(systemName: c.symbol).foregroundStyle(c.color).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.note.isEmpty ? c.title : e.note)
                if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(usd(e.usdAmount)).monospacedDigit()
        }
    }
}
