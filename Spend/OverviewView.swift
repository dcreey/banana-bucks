import SwiftUI
import SwiftData
import Charts

struct CategoryTotal: Identifiable {
    let name: String
    let total: Double
    var id: String { name }
}

enum ReportScope: String, CaseIterable, Identifiable {
    case month = "Month", week = "Week"
    var id: String { rawValue }
}

struct OverviewView: View {
    @Query private var allocations: [Allocation]
    @Query private var expenses: [Expense]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @State private var scope = ReportScope.month
    @State private var month = Date().monthStart
    @State private var weekStart = Date().weekStart
    @State private var showAdd = false
    @State private var showNewTrip = false
    @Query(sort: \Trip.startDate, order: .reverse) private var allTrips: [Trip]
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    private var trips: [Trip] { allTrips.filter { $0.profile?.id == profileID } }

    private var profileID: UUID? { profiles.active(activeID)?.id }
    private func mine(_ e: Expense?) -> Bool { e?.profile?.id == profileID }

    /// Month reads allocations (a spread expense lands in each month it covers); week goes by transaction date.
    private var rows: [CategoryTotal] {
        let pairs: [(String, Double)]
        switch scope {
        case .month:
            pairs = allocations
                .filter { mine($0.expense) && Calendar.current.isDate($0.when, equalTo: month, toGranularity: .month) }
                .map { ($0.expense?.category ?? "Other", $0.usd) }
        case .week:
            pairs = weekExpenses.filter { !$0.isSpread }.map { ($0.category, $0.usdAmount) }
        }
        return Dictionary(grouping: pairs, by: \.0)
            .map { CategoryTotal(name: $0.key, total: $0.value.reduce(0) { $0 + $1.1 }) }
            .sorted { $0.total > $1.total }
    }
    private var weekExpenses: [Expense] {
        expenses.filter { mine($0) && Calendar.current.isDate($0.date, equalTo: weekStart, toGranularity: .weekOfYear) }
    }
    private var hiddenSpread: Int { scope == .week ? weekExpenses.filter(\.isSpread).count : 0 }
    private var total: Double { rows.reduce(0) { $0 + $1.total } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    TripStrip(trips: trips) { showNewTrip = true }
                    Picker("Scope", selection: $scope) {
                        ForEach(ReportScope.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                    switcher
                    if rows.isEmpty {
                        ContentUnavailableView("Nothing spent", systemImage: "leaf",
                                               description: Text(tr("No expenses in this \(scope.rawValue.lowercased()).")))
                            .padding(24).frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                    } else {
                        donut
                        RankedList(rows: rows)
                    }
                    if hiddenSpread > 0 {
                        Text(hiddenSpread == 1 ? tr("1 spread expense not shown here; see Month.")
                             : tr("%lld spread expenses not shown here; see Month.", hiddenSpread))
                            .font(.footnote).foregroundStyle(.secondary)
                            .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
                    }
                }
                .padding(16)
            }
            .contentMargins(.bottom, 80, for: .scrollContent)
            .background(AppBackground())
            .navigationTitle("Overview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.deepGreen.opacity(0.92), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .topBarLeading) { ProfileMenu() } }
            .overlay(alignment: .bottom) { AddExpenseButton { showAdd = true } }
            .sheet(isPresented: $showAdd) { EntryView() }
            .sheet(isPresented: $showNewTrip) { TripEditor(trip: nil) }
        }
    }

    @ViewBuilder private var switcher: some View {
        switch scope {
        case .month:
            stepper(title: month.formatted(.dateTime.month(.wide).year().locale(Lang.locale)),
                    back: { month = month.addingMonths(-1) },
                    forward: { month = month.addingMonths(1) },
                    reset: { month = Date().monthStart })
        case .week:
            let end = Calendar.current.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
            stepper(title: "\(weekStart.formatted(.dateTime.month(.abbreviated).day().locale(Lang.locale))) – \(end.formatted(.dateTime.month(.abbreviated).day().locale(Lang.locale)))",
                    back: { weekStart = weekStart.addingWeeks(-1) },
                    forward: { weekStart = weekStart.addingWeeks(1) },
                    reset: { weekStart = Date().weekStart })
        }
    }

    private func stepper(title: String, back: @escaping () -> Void,
                         forward: @escaping () -> Void, reset: @escaping () -> Void) -> some View {
        HStack {
            Button(action: back) { Image(systemName: "chevron.left") }
            Spacer()
            Button(action: reset) { Text(title).font(.headline) }.buttonStyle(.plain)
            Spacer()
            Button(action: forward) { Image(systemName: "chevron.right") }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
    }

    private var donut: some View {
        Chart(rows) { r in
            SectorMark(angle: .value("USD", r.total), innerRadius: .ratio(0.64), angularInset: 1.5)
                .cornerRadius(4)
                .foregroundStyle(Categories.info(r.name).color)
        }
        .frame(height: 230)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        .chartLegend(.hidden)
        .overlay {
            VStack(spacing: 2) {
                Text("Total").font(.caption).foregroundStyle(.secondary)
                Text(usd(total)).font(.title.weight(.semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.5).frame(width: 130)
            }
        }
    }
}

/// Categories ranked by amount, each with its share and a bar relative to the largest.
struct RankedList: View {
    let rows: [CategoryTotal]
    private var total: Double { rows.reduce(0) { $0 + $1.total } }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                let c = Categories.info(r.name)
                VStack(spacing: 6) {
                    HStack(spacing: 12) {
                        Image(systemName: c.symbol).foregroundStyle(c.color).frame(width: 24)
                        Text(c.title)
                        Spacer()
                        Text("\(total > 0 ? Int((r.total / total * 100).rounded()) : 0)%").foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                        Text(usd(r.total)).monospacedDigit().lineLimit(1).fixedSize().frame(minWidth: 80, alignment: .trailing)
                    }
                    GeometryReader { g in
                        Capsule().fill(c.color.opacity(0.85))
                            .frame(width: g.size.width * (max(rows.first?.total ?? 0, 0) > 0 ? max(r.total, 0) / rows[0].total : 0), height: 4)
                    }
                    .frame(height: 4)
                }
                .padding(.vertical, 10).padding(.horizontal, 14)
                if i < rows.count - 1 { Divider().padding(.leading, 50) }
            }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
    }
}

extension Date {
    var weekStart: Date { Calendar.current.dateInterval(of: .weekOfYear, for: self)?.start ?? self }
    func addingWeeks(_ n: Int) -> Date { Calendar.current.date(byAdding: .weekOfYear, value: n, to: self) ?? self }
}
