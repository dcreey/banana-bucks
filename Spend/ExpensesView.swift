import SwiftUI
import SwiftData

struct ExpensesView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Expense.date, order: .reverse) private var allExpenses: [Expense]
    @Query private var allTrips: [Trip]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @State private var showAdd = false
    @State private var editing: Expense?
    /// What the ring covers: every trip, or one trip (whole, or a single week of it).
    @State private var ringTripID: PersistentIdentifier?
    @State private var ringByWeek = false
    @State private var ringWeek = Date().weekStart
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    private var trips: [Trip] { allTrips.filter { $0.profile?.id == profiles.active(activeID)?.id } }

    private var expenses: [Expense] { allExpenses.filter { $0.profile?.id == profiles.active(activeID)?.id } }

    private var ringTrip: Trip? { trips.first { $0.persistentModelID == ringTripID } }

    private var weekTitle: String {
        var start = ringWeek
        var end = Calendar.current.date(byAdding: .day, value: 6, to: ringWeek) ?? ringWeek
        if let t = ringTrip { start = max(start, t.start); end = min(end, t.lastDay) }
        let f = Date.FormatStyle().month(.abbreviated).day().locale(Lang.locale)
        return start == end ? start.formatted(f) : "\(start.formatted(f)) – \(end.formatted(f))"
    }

    /// Moves the ring's week, staying inside the trip's weeks.
    private func stepWeek(_ n: Int) {
        guard let t = ringTrip else { return }
        let next = ringWeek.addingWeeks(n)
        if next >= t.start.weekStart && next <= t.lastDay.weekStart { ringWeek = next }
    }

    private func pickTrip(_ t: Trip?) {
        ringTripID = t?.persistentModelID
        guard let t else { ringByWeek = false; return }
        // Open on the week containing today when the trip covers it, else its latest week.
        ringWeek = min(max(Date().weekStart, t.start.weekStart), t.lastDay.weekStart)
    }

    private var ringControls: some View {
        VStack(spacing: 10) {
            Menu {
                Button { pickTrip(nil) } label: {
                    Text("All trips"); if ringTrip == nil { Image(systemName: "checkmark") }
                }
                ForEach(trips.sorted { $0.start > $1.start }) { t in
                    Button { pickTrip(t) } label: {
                        Text(t.name); if t.persistentModelID == ringTripID { Image(systemName: "checkmark") }
                    }
                }
            } label: {
                HStack {
                    Label("Trip", systemImage: "airplane")
                    Spacer()
                    Text(ringTrip?.name ?? tr("All trips")).foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
                .padding(14).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            }
            .buttonStyle(.plain)
            if ringTrip != nil {
                Picker("Scope", selection: $ringByWeek) {
                    Text("Full trip").tag(false)
                    Text("Week").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(4).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                if ringByWeek {
                    HStack {
                        Button { stepWeek(-1) } label: { Image(systemName: "chevron.left") }
                        Spacer()
                        Text(weekTitle).font(.headline)
                        Spacer()
                        Button { stepWeek(1) } label: { Image(systemName: "chevron.right") }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var categoryRows: [CategoryTotal] {
        var sums: [String: Double] = [:]
        if let t = ringTrip {
            let from = max(ringWeek, t.start)
            let to = min(Calendar.current.date(byAdding: .day, value: 6, to: ringWeek) ?? ringWeek, t.lastDay)
            for e in t.members {
                let v = ringByWeek ? e.share(of: t, from: from, to: to) : e.usdAmount
                if v > 0 { sums[e.category, default: 0] += v }
            }
        } else {
            for e in expenses { sums[e.category, default: 0] += e.usdAmount }
        }
        return sums.map { CategoryTotal(name: $0.key, total: $0.value) }.sorted { $0.total > $1.total }
    }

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
                        Section {
                            ringControls
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets())
                            if categoryRows.isEmpty {
                                Text("Nothing spent").foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity).padding(24)
                                    .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
                                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                            } else {
                                CategoryDonut(rows: categoryRows)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets())
                            }
                        }
                        if !wholeTrip.isEmpty {
                            Section(header: Text("Whole trip").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(Capsule().fill(Theme.card))) {
                                ForEach(wholeTrip) { e in
                                    Button { editing = e } label: { ExpenseRow(expense: e) }.foregroundStyle(.primary)
                                }
                                .onDelete { idx in idx.forEach { ctx.delete(wholeTrip[$0]) } }
                                .listRowBackground(Theme.card)
                            }
                        }
                        ForEach(days, id: \.day) { group in
                            Section(header: Text(title(group.day)).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(Capsule().fill(Theme.card))) {
                                ForEach(group.items) { e in
                                    Button { editing = e } label: { ExpenseRow(expense: e) }.foregroundStyle(.primary)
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
                if !parts.isEmpty { Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(usd(e.usdAmount)).monospacedDigit()
        }
        .contentShape(Rectangle())
    }
}
