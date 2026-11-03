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
                            if t.isShared { Image(systemName: "person.2.fill").font(.caption2) }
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
                if let trip { TripSharingSection(trip: trip) }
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
            .confirmationDialog("Delete this trip and its expenses?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let trip { EventLog.deleteTrip(trip, in: ctx) }
                    dismiss()
                    onDelete()
                }
            } message: { Text(trip?.deleteWarning ?? "") }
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
            try? ctx.save()
            EventLog.tripSaved(trip)
        } else {
            let t = Trip(name: trimmed, start: start, end: hasEnd ? end : nil)
            t.profile = profiles.active(activeID)
            ctx.insert(t)
            try? ctx.save()
            EventLog.tripSaved(t)
        }
        dismiss()
    }
}

/// One week or month of a trip, clipped to the trip's dates, with what was spent in it.
struct TripBucket: Identifiable {
    let id: Date
    let from: Date
    let to: Date
    let members: [Expense]
    /// What was spent on, biggest first.
    let cats: [CategoryTotal]
    var total: Double { cats.reduce(0) { $0 + $1.total } }
}

extension Trip {
    /// Weeks or months that have started, newest first. A trip that hasn't begun has none.
    func buckets(_ scope: ReportScope) -> [TripBucket] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let unit: Calendar.Component = scope == .week ? .weekOfYear : .month
        let all = members
        var out: [TripBucket] = []
        var cursor = scope == .week ? start.weekStart : start.monthStart
        while cursor <= min(lastDay, today), out.count < 400 {
            let next = cal.date(byAdding: unit, value: 1, to: cursor) ?? lastDay.addingTimeInterval(86400)
            let from = max(cursor, start)
            let to = min(cal.date(byAdding: .day, value: -1, to: next) ?? next, lastDay)
            var sums: [String: Double] = [:]
            var inside: [Expense] = []
            for e in all {
                let share = e.share(of: self, from: from, to: to)
                if share > 0 { sums[e.category, default: 0] += share; inside.append(e) }
            }
            let cats = sums.map { CategoryTotal(name: $0.key, total: $0.value) }.sorted { $0.total > $1.total }
            out.append(TripBucket(id: cursor, from: from, to: to,
                                  members: inside.sorted { $0.date > $1.date }, cats: cats))
            cursor = next
        }
        return out.reversed()
    }
}

/// A trip's spending by week or month, for the weeks that have started. Each card opens that period's expenses.
struct TripBreakdown: View {
    let trip: Trip
    @State private var scope = ReportScope.week
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @AppStorage("budgetPlans") private var plansJSON = ""
    @AppStorage("activeProfile") private var activeID = ""

    private var plan: BudgetPlan? {
        plansJSON.data(using: .utf8).flatMap { try? JSONDecoder().decode([String: BudgetPlan].self, from: $0) }?[activeID]
    }

    private func label(_ b: TripBucket) -> String {
        scope == .week ? range(b.from, b.to) : b.id.formatted(.dateTime.month(.wide).year().locale(Lang.locale))
    }

    var body: some View {
        let buckets = trip.buckets(scope)
        let peak = buckets.map(\.total).max() ?? 0
        VStack(spacing: 12) {
            Picker("Scope", selection: $scope) {
                ForEach(ReportScope.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))

            if buckets.isEmpty {
                ContentUnavailableView("Nothing yet", systemImage: "calendar",
                                       description: Text("This trip hasn't started."))
                    .padding(24).frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            }
            VStack(spacing: 14) {
                ForEach(buckets) { b in
                    NavigationLink { BucketExpensesView(trip: trip, bucket: b, title: label(b)) } label: {
                        card(b, peak: peak)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func card(_ b: TripBucket, peak: Double) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(label(b)).font(.headline)
                Spacer()
                Text(usd(b.total)).font(.headline.monospacedDigit()).foregroundStyle(b.total > 0 ? .primary : .secondary)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            if let plan, plan.monthly > 0 {
                let left = plan.allowance(plan.monthly, from: b.from, to: b.to) - b.total
                HStack {
                    Text(tr("Spent %@", usd(b.total)))
                    Spacer()
                    Text(left >= 0 ? tr("%@ left", usd(left)) : tr("%@ over", usd(-left)))
                        .foregroundStyle(left >= 0 ? Color.secondary : Color.red)
                }
                .font(.caption)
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
        .contentShape(Rectangle())
    }
}

/// The expenses behind one week or month of a trip; tap one to edit it, swipe to delete.
struct BucketExpensesView: View {
    let trip: Trip
    let bucket: TripBucket
    let title: String
    @Environment(\.modelContext) private var ctx
    @State private var editing: Expense?
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    var body: some View {
        // Rows can be deleted or re-dated out of this period while the screen is up.
        let rows = bucket.members.filter { !$0.isDeleted && $0.share(of: trip, from: bucket.from, to: bucket.to) > 0 }
        List {
            Section {
                ForEach(rows) { e in
                    Button { if e.isMine { editing = e } } label: { ExpenseRow(expense: e, showTrip: false, showDate: true) }
                        .foregroundStyle(.primary)
                        .deleteDisabled(!e.isMine)
                }
                .onDelete { $0.forEach { if rows[$0].isMine { EventLog.delete(rows[$0], in: ctx) } } }
                .listRowBackground(Theme.card)
            } footer: {
                if rows.contains(where: \.spansTrip) {
                    Text("Spread-across-trip expenses are shown in full here but only their share counts in this period.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.deepGreen.opacity(0.92), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .sheet(item: $editing) { EntryView(editing: $0) }
    }
}
