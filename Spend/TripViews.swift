import SwiftUI
import SwiftData
import MapKit

func shortDate(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().locale(Lang.locale)) }
func range(_ a: Date, _ b: Date?) -> String {
    guard let b else { return "\(shortDate(a)) – \(tr("Ongoing"))" }
    return a == b ? shortDate(a) : "\(shortDate(a)) – \(shortDate(b))"
}

func tripRange(_ t: Trip) -> String { range(t.start, t.end) }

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
    @State private var places: [TripPlace] = []
    var onDelete: () -> Void = {}

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 16) {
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
                TripPlacesSection(places: $places)
                if let trip { TripSharingSection(trip: trip) }
                if let trip { TripBudgetEditor(trip: trip) }
                if trip != nil {
                    Button("Delete trip", role: .destructive) { confirmDelete = true }.padding(.top, 8)
                }
            }
            .padding(16) }
            .scrollDismissesKeyboard(.interactively)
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
                name = trip.name; start = trip.start; hasEnd = !trip.isOngoing; end = trip.end ?? trip.start; places = trip.places
            }
        }
    }

    private func save() {
        if let trip {
            trip.name = trimmed
            trip.startDate = Calendar.current.startOfDay(for: start)
            trip.endDate = hasEnd ? Calendar.current.startOfDay(for: end) : nil
            let placesChanged = trip.places.map(\.id) != places.map(\.id)
            trip.places = places
            try? ctx.save()
            EventLog.tripSaved(trip)
            // Weeks closed before the trip had places get their history now.
            if placesChanged { Task { await EventLog.fillHistory(trip) } }
        } else {
            let t = Trip(name: trimmed, start: start, end: hasEnd ? end : nil)
            t.profile = profiles.active(activeID)
            t.places = places
            ctx.insert(t)
            try? ctx.save()
            EventLog.tripSaved(t)
        }
        dismiss()
    }
}

/// Where the trip goes: cities, states or countries. Their Wikipedia articles are looked up as they are added, and the
/// trip's stories tell real history from them.
struct TripPlacesSection: View {
    @Binding var places: [TripPlace]
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Places").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 0) {
                ForEach(places) { p in
                    HStack(spacing: 12) {
                        Image(systemName: "mappin.circle.fill").foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name)
                            if !p.detail.isEmpty { Text(p.detail).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Button { withAnimation { places.removeAll { $0.id == p.id } } } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("Remove"))
                    }
                    .padding(14)
                    Divider().padding(.leading, 14)
                }
                Button { adding = true } label: {
                    Label("Add place", systemImage: "plus.circle.fill").frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            Text("Where you're going. The trip's stories tell real history from these places.")
                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $adding) {
            PlaceSearch { p in
                guard !places.contains(where: { $0.name == p.name && $0.detail == p.detail }) else { return }
                places.append(p)
                Task {
                    let t = await PlaceStories.titles(for: p)
                    if let i = places.firstIndex(where: { $0.id == p.id }) { places[i].wikiEN = t.en; places[i].wikiES = t.es }
                }
            }
        }
    }
}

/// Apple's place search, limited to cities, states and countries where the system allows it.
@MainActor final class PlaceCompleter: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = .address
        if #available(iOS 18.0, *) {
            completer.addressFilter = MKAddressFilter(including: [.locality, .administrativeArea, .country])
        }
    }

    func search(_ q: String) {
        if q.trimmingCharacters(in: .whitespaces).isEmpty { results = [] } else { completer.queryFragment = q }
    }

    nonisolated func completerDidUpdateResults(_ c: MKLocalSearchCompleter) {
        MainActor.assumeIsolated { results = c.results }
    }

    nonisolated func completer(_ c: MKLocalSearchCompleter, didFailWithError error: Error) {}
}

struct PlaceSearch: View {
    let onPick: (TripPlace) -> Void
    @StateObject private var completer = PlaceCompleter()
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    /// "Kyoto, Japan" with no subtitle becomes Kyoto / Japan.
    private func place(_ r: MKLocalSearchCompletion) -> TripPlace {
        if r.subtitle.isEmpty, let comma = r.title.firstIndex(of: ",") {
            return TripPlace(name: String(r.title[..<comma]),
                             detail: r.title[r.title.index(after: comma)...].trimmingCharacters(in: .whitespaces))
        }
        return TripPlace(name: r.title, detail: r.subtitle)
    }

    var body: some View {
        NavigationStack {
            List(completer.results, id: \.self) { r in
                Button {
                    onPick(place(r))
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).foregroundStyle(.primary)
                        if !r.subtitle.isEmpty { Text(r.subtitle).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("City, state or country"))
            .onChange(of: text) { _, q in completer.search(q) }
            .navigationTitle("Add place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CancelToolbarItem { dismiss() } }
        }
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

/// The expenses behind one week or month of a trip; tap one to edit it, swipe to delete.
struct BucketExpensesView: View {
    let trip: Trip
    let bucket: TripBucket
    let title: String
    @Environment(\.modelContext) private var ctx
    @State private var editing: Expense?
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @AppStorage("hidePrepaid") private var hidePrepaid = false

    var body: some View {
        // Rows can be deleted or re-dated out of this period while the screen is up.
        let rows = bucket.members.filter {
            !$0.isDeleted && $0.share(of: trip, from: bucket.from, to: bucket.to) > 0 && !(hidePrepaid && $0.isPrepaid)
        }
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
