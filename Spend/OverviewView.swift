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
    @Query private var expenses: [Expense]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @Query(sort: \Trip.startDate, order: .reverse) private var allTrips: [Trip]
    @AppStorage("activeProfile") private var activeID = ""
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @State private var selectedID: PersistentIdentifier?
    @State private var showAdd = false
    @State private var showNewTrip = false
    @State private var showEdit = false

    private var profileID: UUID? { profiles.active(activeID)?.id }
    private var trips: [Trip] { allTrips.filter { $0.profile?.id == profileID } }

    /// The trip being viewed: the user's pick, else the one happening now, else the next one coming, else the latest.
    private var selected: Trip? {
        if let selectedID, let t = trips.first(where: { $0.persistentModelID == selectedID }) { return t }
        return trips.filter(\.isActive).first ?? trips.filter(\.isUpcoming).last ?? trips.first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    TripPicker(trips: trips, selected: selected, onSelect: { selectedID = $0.persistentModelID },
                               onNew: { showNewTrip = true })
                    if let trip = selected {
                        TripSummary(trip: trip)
                    } else {
                        ContentUnavailableView("No trips yet", systemImage: "airplane",
                                               description: Text("Create a trip to start tracking expenses."))
                            .padding(24).frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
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
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ProfileMenu() }
                if selected != nil { ToolbarItem(placement: .topBarTrailing) { Button("Edit") { showEdit = true } } }
            }
            .overlay(alignment: .bottom) { if selected != nil { AddExpenseButton { showAdd = true } } }
            .sheet(isPresented: $showAdd) { EntryView(trip: selected, onSaved: { selectedID = $0.persistentModelID }) }
            .sheet(isPresented: $showNewTrip) { TripEditor(trip: nil) }
            .sheet(isPresented: $showEdit) { if let selected { TripEditor(trip: selected) } }
        }
    }
}

/// The selected trip front and centre: name, dates, total, category breakdown and its expenses.
struct TripSummary: View {
    let trip: Trip

    private var members: [Expense] { trip.members }
    private var rows: [CategoryTotal] {
        Dictionary(grouping: members, by: \.category)
            .map { CategoryTotal(name: $0.key, total: $0.value.reduce(0) { $0 + $1.usdAmount }) }
            .sorted { $0.total > $1.total }
    }
    private var status: String { trip.isActive ? tr("Active") : trip.isUpcoming ? tr("Upcoming") : tr("Past") }

    var body: some View {
        if trip.isDeleted { Color.clear } else { content }
    }

    @ViewBuilder private var content: some View {
        VStack(spacing: 20) {
            header
            TripBreakdown(trip: trip)
            if rows.isEmpty {
                ContentUnavailableView("Nothing spent", systemImage: "leaf",
                                       description: Text("No expenses in this trip yet."))
                    .padding(24).frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            } else {
            }
        }
    }

    private var header: some View {
        let count = trip.members.count
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(trip.name).font(.title2.weight(.bold)).lineLimit(1)
                Text(status).font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(trip.isActive ? Theme.yellow : Color.white.opacity(0.15)))
                    .foregroundStyle(trip.isActive ? Theme.deepGreen : Color.white)
            }
            Text(usd(trip.total)).font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.5)
            Text("\(tripRange(trip)) · \(trip.dayCount == 1 ? tr("1 day") : tr("%lld days", trip.dayCount)) · \(count == 1 ? tr("1 expense") : tr("%lld expenses", count))")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(20)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
    }
}

/// Ring of category shares with the total in the middle.
struct CategoryDonut: View {
    let rows: [CategoryTotal]
    private var total: Double { rows.reduce(0) { $0 + $1.total } }

    var body: some View {
        Chart(rows) { r in
            SectorMark(angle: .value("USD", r.total), innerRadius: .ratio(0.64), angularInset: 1.5)
                .cornerRadius(4)
                .foregroundStyle(Categories.info(r.name).color)
        }
        .frame(height: 200)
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
