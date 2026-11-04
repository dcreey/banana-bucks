import SwiftUI
import SwiftData

struct ExpensesView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Expense.date, order: .reverse) private var allExpenses: [Expense]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @State private var showAdd = false
    @State private var editing: Expense?
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    private var expenses: [Expense] { allExpenses.filter { $0.profile?.id == profiles.active(activeID)?.id } }

    private var wholeTrip: [Expense] { expenses.filter(\.spansTrip) }

    private var days: [(day: Date, items: [Expense])] {
        Dictionary(grouping: expenses.filter { !$0.spansTrip }) { Calendar.current.startOfDay(for: $0.date) }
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
                            Section(header: HStack {
                                Text(title(group.day))
                                Text(usd(group.items.reduce(0) { $0 + $1.usdAmount })).monospacedDigit()
                            }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Capsule().fill(Theme.card))) {
                                ForEach(group.items) { e in
                                    Button { if e.isMine { editing = e } } label: { ExpenseRow(expense: e) }.foregroundStyle(.primary)
                                        .deleteDisabled(!e.isMine)
                                }
                                .onDelete { idx in idx.forEach { if group.items[$0].isMine { EventLog.delete(group.items[$0], in: ctx) } } }
                                .listRowBackground(Theme.card)
                            }
                        }
                        if !wholeTrip.isEmpty {
                            Section(header: Text("Whole trip").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(Capsule().fill(Theme.card))) {
                                ForEach(wholeTrip) { e in
                                    Button { if e.isMine { editing = e } } label: { ExpenseRow(expense: e) }.foregroundStyle(.primary)
                                        .deleteDisabled(!e.isMine)
                                }
                                .onDelete { idx in idx.forEach { if wholeTrip[$0].isMine { EventLog.delete(wholeTrip[$0], in: ctx) } } }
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
            .toolbar { ToolbarItem(placement: .topBarLeading) { ProfileMenu() } }
            .overlay(alignment: .bottom) { AddExpenseButton { showAdd = true } }
            .sheet(isPresented: $showAdd) { EntryView() }
            .sheet(item: $editing) { EntryView(editing: $0) }
        }
    }

    private func title(_ day: Date) -> String {
        Calendar.current.isDateInToday(day) ? tr("Today")
            : Calendar.current.isDateInYesterday(day) ? tr("Yesterday")
            : day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(Lang.locale))
    }
}

/// One expense line. `showTrip` adds the owning trip's name; `showDate` adds the day.
struct ExpenseRow: View {
    let expense: Expense
    var showTrip = true
    var showDate = false
    @AppStorage("personNames") private var namesJSON = ""     // redraws the row when a name is learned

    private var trip: Trip? { showTrip ? expense.owner : nil }

    var body: some View {
        let e = expense, c = Categories.info(e.category)
        var parts: [String] = []
        if showDate && !e.spansTrip { parts.append(e.date.formatted(.dateTime.month(.abbreviated).day().locale(Lang.locale))) }
        if e.currency != "USD" { parts.append(e.amount.formatted(.currency(code: e.currency))) }
        if let t = trip { parts.append(t.name) }
        if e.spansTrip { parts.append(tr("Spread across trip")) }
        if e.isSpread { parts.append(tr("Spread over %lld dates", e.allocations.count)) }
        return HStack(spacing: 12) {
            Image(systemName: c.symbol).foregroundStyle(c.color).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.note.isEmpty ? c.title : e.note)
                if e.authorID != nil || !parts.isEmpty {
                    HStack(spacing: 6) {
                        if e.authorID != nil {
                            HStack(spacing: 3) {
                                Image(systemName: "person.fill")
                                Text(EventLog.name(for: e.authorID ?? "", stored: e.authorName)).lineLimit(1)
                            }
                            .font(.caption2.weight(.semibold)).fixedSize()
                            .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Capsule().fill(Theme.accent.opacity(0.9)))
                                .foregroundStyle(Theme.deepGreen)
                        }
                        if !parts.isEmpty { Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            Spacer()
            Text(usd(e.usdAmount)).monospacedDigit()
        }
        .contentShape(Rectangle())
    }
}
