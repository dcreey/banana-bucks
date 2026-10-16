import SwiftUI
import SwiftData

private func shortDate(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().locale(Lang.locale)) }
private func range(_ a: Date, _ b: Date) -> String { a == b ? shortDate(a) : "\(shortDate(a)) – \(shortDate(b))" }

/// Horizontal row of trip cards on the home screen, with a card to create a new trip.
struct TripStrip: View {
    let trips: [Trip]
    let onNew: () -> Void
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    /// Active trips first, then upcoming, then past (newest first).
    private var sorted: [Trip] {
        func rank(_ t: Trip) -> Int { t.isActive ? 0 : t.isUpcoming ? 1 : 2 }
        return trips.sorted { (rank($0), -$0.start.timeIntervalSince1970) < (rank($1), -$1.start.timeIntervalSince1970) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Trips").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Button(action: onNew) {
                        VStack(spacing: 8) {
                            Image(systemName: "plus").font(.title2)
                            Text("New trip").font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(Theme.deepGreen)
                        .frame(width: 110, height: 104)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.yellow))
                    }
                    .buttonStyle(.plain)
                    ForEach(sorted) { t in
                        NavigationLink { TripDetailView(trip: t) } label: { card(t) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func card(_ t: Trip) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(t.name).font(.headline).lineLimit(1)
                if t.isActive {
                    Circle().fill(Theme.yellow).frame(width: 8, height: 8)
                }
            }
            Text(range(t.start, t.end)).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(usd(t.total)).font(.title3.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(width: 170, height: 104, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(t.isActive ? Theme.yellow : .clear, lineWidth: 1.5))
    }
}

/// Create a trip (`trip == nil`) or edit one: a name and a date range.
struct TripEditor: View {
    let trip: Trip?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @State private var name = ""
    @State private var start = Date()
    @State private var end = Date()
    @State private var confirmDelete = false
    var onDelete: () -> Void = {}

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                TextField("Name", text: $name)
                    .padding(14).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                VStack(spacing: 0) {
                    DatePicker("Starts", selection: $start, displayedComponents: .date).padding(14)
                        .onChange(of: start) { _, s in if end < s { end = s } }
                    Divider().padding(.leading, 14)
                    DatePicker("Ends", selection: $end, in: start..., displayedComponents: .date).padding(14)
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                Text("Expenses dated within these days join the trip automatically.")
                    .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                if trip != nil {
                    Button("Delete trip", role: .destructive) { confirmDelete = true }.padding(.top, 8)
                }
                Spacer()
            }
            .padding(16)
            .background(AppBackground())
            .navigationTitle(trip == nil ? "New trip" : "Edit trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CancelToolbarItem { dismiss() } }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) { Text("Save").frame(maxWidth: .infinity) }
                    .buttonStyle(YellowButtonStyle())
                    .disabled(trimmed.isEmpty)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.bar)
            }
            .confirmationDialog("Delete this trip?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let trip { ctx.delete(trip) }
                    dismiss()
                    onDelete()
                }
            } message: { Text("Its expenses are kept.") }
            .onAppear {
                guard let trip else { return }
                name = trip.name; start = trip.start; end = trip.end
            }
        }
    }

    private func save() {
        if let trip {
            trip.name = trimmed
            trip.startDate = Calendar.current.startOfDay(for: start)
            trip.endDate = Calendar.current.startOfDay(for: end)
        } else {
            let t = Trip(name: trimmed, start: start, end: end)
            t.profile = profiles.active(activeID)
            ctx.insert(t)
        }
        dismiss()
    }
}

/// One trip: running total, a week or month spread across its dates, and a category breakdown.
struct TripDetailView: View {
    let trip: Trip
    @Environment(\.dismiss) private var dismiss
    @State private var scope = ReportScope.week
    @State private var showEdit = false
    @State private var showAdd = false
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    private struct Bucket: Identifiable {
        let id: Date
        let from: Date
        let to: Date
        var total: Double
    }

    /// One bucket per week or month overlapping the trip, including empty ones, clipped to the trip's dates.
    private var buckets: [Bucket] {
        let cal = Calendar.current
        let granularity: Calendar.Component = scope == .week ? .weekOfYear : .month
        var out: [Bucket] = []
        var cursor = scope == .week ? trip.start.weekStart : trip.start.monthStart
        while cursor <= trip.end, out.count < 400 {
            let next = cal.date(byAdding: scope == .week ? .weekOfYear : .month, value: 1, to: cursor) ?? trip.end.addingTimeInterval(86400)
            let from = max(cursor, trip.start)
            let to = min(cal.date(byAdding: .day, value: -1, to: next) ?? next, trip.end)
            let total = trip.members.filter { cal.isDate($0.date, equalTo: cursor, toGranularity: granularity) }
                .reduce(0) { $0 + $1.usdAmount }
            out.append(Bucket(id: cursor, from: from, to: to, total: total))
            cursor = next
        }
        return out
    }

    private var categories: [CategoryTotal] {
        Dictionary(grouping: trip.members, by: \.category)
            .map { CategoryTotal(name: $0.key, total: $0.value.reduce(0) { $0 + $1.usdAmount }) }
            .sorted { $0.total > $1.total }
    }

    private func label(_ b: Bucket) -> String {
        scope == .week ? range(b.from, b.to) : b.id.formatted(.dateTime.month(.wide).year().locale(Lang.locale))
    }

    var body: some View {
        // The editor can delete the trip while this screen is still up; don't read a deleted model.
        if trip.isDeleted { Color.clear } else { content }
    }

    @ViewBuilder private var content: some View {
        let count = trip.members.count
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 4) {
                    Text("Trip total").font(.caption).foregroundStyle(.secondary)
                    Text(usd(trip.total)).font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text("\(range(trip.start, trip.end)) · \(trip.dayCount == 1 ? tr("1 day") : tr("%lld days", trip.dayCount)) · \(count == 1 ? tr("1 expense") : tr("%lld expenses", count))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(20)
                .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))

                Picker("Scope", selection: $scope) {
                    ForEach(ReportScope.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))

                let peak = buckets.map(\.total).max() ?? 0
                VStack(spacing: 0) {
                    ForEach(Array(buckets.enumerated()), id: \.element.id) { i, b in
                        VStack(spacing: 6) {
                            HStack {
                                Text(label(b))
                                Spacer()
                                Text(usd(b.total)).monospacedDigit().foregroundStyle(b.total > 0 ? .primary : .secondary)
                            }
                            GeometryReader { g in
                                Capsule().fill(Theme.accent.opacity(0.85))
                                    .frame(width: peak > 0 ? g.size.width * b.total / peak : 0, height: 4)
                            }
                            .frame(height: 4)
                        }
                        .padding(.vertical, 10).padding(.horizontal, 14)
                        if i < buckets.count - 1 { Divider().padding(.leading, 14) }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))

                if !categories.isEmpty { RankedList(rows: categories) }
            }
            .padding(16)
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .background(AppBackground())
        .navigationTitle(trip.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.deepGreen.opacity(0.92), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Edit") { showEdit = true } } }
        .overlay(alignment: .bottom) { AddExpenseButton { showAdd = true } }
        .sheet(isPresented: $showAdd) { EntryView() }
        .sheet(isPresented: $showEdit) { TripEditor(trip: trip, onDelete: { dismiss() }) }
    }
}
