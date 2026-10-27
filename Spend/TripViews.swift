import SwiftUI
import SwiftData

func shortDate(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().locale(Lang.locale)) }
func range(_ a: Date, _ b: Date?) -> String {
    guard let b else { return "\(shortDate(a)) – \(tr("Ongoing"))" }
    return a == b ? shortDate(a) : "\(shortDate(a)) – \(shortDate(b))"
}

func tripRange(_ t: Trip) -> String { range(t.start, t.end) }

/// Horizontal chips for choosing which trip the home screen shows; the chosen one is highlighted.
struct TripPicker: View {
    let trips: [Trip]
    let selected: Trip?
    let onSelect: (Trip) -> Void
    let onNew: () -> Void
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    /// Active trips first, then upcoming, then past (newest first).
    private var sorted: [Trip] {
        func rank(_ t: Trip) -> Int { t.isActive ? 0 : t.isUpcoming ? 1 : 2 }
        return trips.sorted { (rank($0), -$0.start.timeIntervalSince1970) < (rank($1), -$1.start.timeIntervalSince1970) }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sorted) { t in
                    let on = t.persistentModelID == selected?.persistentModelID
                    Button { onSelect(t) } label: {
                        HStack(spacing: 6) {
                            if t.isActive { Circle().fill(on ? Theme.deepGreen : Theme.yellow).frame(width: 7, height: 7) }
                            Text(t.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Capsule().fill(on ? Theme.yellow : Theme.card))
                        .foregroundStyle(on ? Theme.deepGreen : Color.white)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: onNew) {
                    Image(systemName: "plus").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Capsule().stroke(Theme.yellow, lineWidth: 1.5))
                        .foregroundStyle(Theme.yellow)
                }
                .buttonStyle(.plain)
            }
        }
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
    @State private var hasEnd = true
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
                    Toggle("Has an end date", isOn: $hasEnd.animation()).padding(14)
                    if hasEnd {
                        Divider().padding(.leading, 14)
                        DatePicker("Ends", selection: $end, in: start..., displayedComponents: .date).padding(14)
                    }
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
                name = trip.name; start = trip.start; hasEnd = !trip.isOngoing; end = trip.end ?? trip.start
            }
        }
    }

    private func save() {
        if let trip {
            trip.name = trimmed
            trip.startDate = Calendar.current.startOfDay(for: start)
            trip.endDate = hasEnd ? Calendar.current.startOfDay(for: end) : nil
        } else {
            let t = Trip(name: trimmed, start: start, end: hasEnd ? end : nil)
            t.profile = profiles.active(activeID)
            ctx.insert(t)
        }
        dismiss()
    }
}

/// A trip's spending by week or month across its dates, with a toggle between the two.
struct TripBreakdown: View {
    let trip: Trip
    @State private var scope = ReportScope.week
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    private struct Bucket: Identifiable {
        let id: Date
        let from: Date
        let to: Date
        var total: Double
        /// What was spent on, biggest first.
        var cats: [CategoryTotal]
    }

    /// One bucket per week or month overlapping the trip, including empty ones, clipped to the trip's dates.
    /// Newest first, so the current period is at the top.
    private var buckets: [Bucket] {
        let cal = Calendar.current
        let granularity: Calendar.Component = scope == .week ? .weekOfYear : .month
        let members = trip.members
        var out: [Bucket] = []
        var cursor = scope == .week ? trip.start.weekStart : trip.start.monthStart
        while cursor <= trip.lastDay, out.count < 400 {
            let next = cal.date(byAdding: scope == .week ? .weekOfYear : .month, value: 1, to: cursor) ?? trip.lastDay.addingTimeInterval(86400)
            let from = max(cursor, trip.start)
            let to = min(cal.date(byAdding: .day, value: -1, to: next) ?? next, trip.lastDay)
            let inBucket = members.filter { cal.isDate($0.date, equalTo: cursor, toGranularity: granularity) }
            let cats = Dictionary(grouping: inBucket, by: \.category)
                .map { CategoryTotal(name: $0.key, total: $0.value.reduce(0) { $0 + $1.usdAmount }) }
                .sorted { $0.total > $1.total }
            out.append(Bucket(id: cursor, from: from, to: to, total: cats.reduce(0) { $0 + $1.total }, cats: cats))
            cursor = next
        }
        return out.reversed()
    }

    private func label(_ b: Bucket) -> String {
        scope == .week ? range(b.from, b.to) : b.id.formatted(.dateTime.month(.wide).year().locale(Lang.locale))
    }

    var body: some View {
        let peak = buckets.map(\.total).max() ?? 0
        VStack(spacing: 12) {
            Picker("Scope", selection: $scope) {
                ForEach(ReportScope.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))

            VStack(spacing: 14) {
                ForEach(buckets) { b in
                    VStack(spacing: 8) {
                        HStack {
                            Text(label(b)).font(.headline)
                            Spacer()
                            Text(usd(b.total)).monospacedDigit().foregroundStyle(b.total > 0 ? .primary : .secondary)
                        }
                        GeometryReader { g in
                            HStack(spacing: 1) {
                                ForEach(b.cats) { c in
                                    Rectangle().fill(Categories.info(c.name).color)
                                        .frame(width: b.total > 0 ? g.size.width * (b.total / peak) * (c.total / b.total) : 0)
                                }
                            }
                            .clipShape(Capsule())
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 6)
                        ForEach(b.cats) { c in
                            let info = Categories.info(c.name)
                            HStack(spacing: 10) {
                                Image(systemName: info.symbol).foregroundStyle(info.color).frame(width: 22)
                                Text(info.title).font(.subheadline)
                                Spacer()
                                Text("\(b.total > 0 ? Int((c.total / b.total * 100).rounded()) : 0)%")
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(usd(c.total)).font(.subheadline.monospacedDigit())
                                    .frame(minWidth: 76, alignment: .trailing)
                            }
                        }
                    }
                    .padding(.vertical, 12).padding(.horizontal, 14)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                }
            }
        }
    }
}
