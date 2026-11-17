import SwiftUI
import SwiftData

/// One monthly spending limit, plus optional monthly limits per category, kept per profile. It applies to every trip:
/// a trip, week or month gets the share of a month it covers. All amounts are USD.
struct BudgetPlan: Codable, Equatable {
    var monthly = 0.0
    var categories: [String: Double] = [:]

    var isEmpty: Bool { monthly <= 0 && !categories.values.contains { $0 > 0 } }

    /// The part of `monthly` that `from...to` covers, counting each calendar month by the fraction of it the range takes.
    func allowance(_ monthly: Double, from: Date, to: Date) -> Double {
        let cal = Calendar.current
        var total = 0.0
        var cursor = from.monthStart
        while cursor <= to {
            let next = cal.date(byAdding: .month, value: 1, to: cursor) ?? to.addingTimeInterval(86400)
            let lo = max(cursor, from), hi = min(cal.date(byAdding: .day, value: -1, to: next) ?? next, to)
            let days = (cal.dateComponents([.day], from: lo, to: hi).day ?? 0) + 1
            let inMonth = cal.range(of: .day, in: .month, for: cursor)?.count ?? 30
            total += monthly * Double(days) / Double(inMonth)
            cursor = next
        }
        return total
    }
}

/// The app's home: how the selected trip is doing against the monthly budget, by week and by month, then the budget
/// itself. Expenses and trips are added from here.
struct BudgetView: View {
    @Query private var allTrips: [Trip]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @AppStorage("budgetPlans") private var plansJSON = ""
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @State private var tripID: PersistentIdentifier?
    @State private var rainID = 0
    @State private var story: SagaEntry?
    @State private var waiting = false
    @State private var showAdd = false
    @State private var showNewTrip = false
    @State private var showEdit = false
    @State private var showSaga = false
    @Environment(\.scenePhase) private var scenePhase

    private var profileKey: String { profiles.active(activeID)?.id.uuidString ?? "" }
    private var trips: [Trip] {
        allTrips.filter { $0.profile?.id == profiles.active(activeID)?.id }.sorted { $0.start > $1.start }
    }
    /// The chosen trip, else the one happening now, else the next one coming, else the latest.
    private var trip: Trip? {
        trips.first { $0.persistentModelID == tripID } ?? trips.first(where: \.isActive) ?? trips.last(where: \.isUpcoming) ?? trips.first
    }

    private var plans: [String: BudgetPlan] {
        plansJSON.data(using: .utf8).flatMap { try? JSONDecoder().decode([String: BudgetPlan].self, from: $0) } ?? [:]
    }
    /// The budget in force: the trip's own when it is shared (everyone on a shared trip has the same one), else the one
    /// kept for this profile. It is edited from the trip's Edit screen.
    private var plan: BudgetPlan {
        if let t = trip, t.usesTripPlan { return t.tripPlan ?? plans[profileKey] ?? BudgetPlan() }
        return plans[profileKey] ?? BudgetPlan()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let trip {
                        tripMenu(trip)
                        if plan.isEmpty {
                            Text("Tap Edit to set a monthly budget and see how this trip is doing.")
                                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                        } else {
                            BudgetProgress(trip: trip, plan: plan)
                            if trip.isShared { WeeksOverCard(trip: trip) }
                        }
                    } else {
                        VStack(spacing: 14) {
                            ContentUnavailableView("No trips yet", systemImage: "airplane",
                                                   description: Text("Create a trip to start tracking expenses."))
                            Button("New trip") { showNewTrip = true }.buttonStyle(YellowButtonStyle())
                        }
                        .padding(24).frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                    }
                }
                .padding(16)
            }
            .contentMargins(.bottom, 80, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackground())
            .navigationTitle("Budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.deepGreen.opacity(0.92), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ProfileMenu() }
                if let trip {
                    ToolbarItem(placement: .topBarTrailing) { SagaBookButton(trip: trip) { showSaga = true } }
                }
                if trip != nil { ToolbarItem(placement: .topBarTrailing) { Button("Edit") { showEdit = true } } }
            }
            .overlay(alignment: .bottom) { if trip != nil { AddExpenseButton { showAdd = true } } }
            .overlay { if rainID > 0 { BananaRain().id(rainID) } }
            .onAppear { showFriendOver() }
            .onChange(of: scenePhase) { _, p in if p == .active { showFriendOver() } }
            .onReceive(NotificationCenter.default.publisher(for: .friendWentOver)) { _ in showFriendOver() }
            .overlay { if let e = story { BananaStory(entry: e) { withAnimation { story = nil } } } }
            #if DEBUG
            .onAppear {
                if UserDefaults.standard.bool(forKey: "demoSadBanana") { EventLog.pendingOver += [EventLog.PendingOver(scope: "", person: "", name: "", over: 123.45, from: Date(), to: Date())] }
                if UserDefaults.standard.bool(forKey: "demoHappyBanana") { EventLog.pendingOver += [EventLog.PendingOver(scope: "", person: "", name: "", over: -64.2, from: Date(), to: Date())] }
                showFriendOver()
            }
            #endif
            .sheet(isPresented: $showAdd) { EntryView(trip: trip, onSaved: { tripID = $0.persistentModelID }) }
            .sheet(isPresented: $showNewTrip) { TripEditor(trip: nil) }
            .sheet(isPresented: $showSaga) { if let trip { SagaLibrary(trip: trip) } }
            .onChange(of: story) { _, now in if now == nil { showFriendOver() } }
            .sheet(isPresented: $showEdit) { if let trip { TripEditor(trip: trip) } }
        }
    }

    /// The next closed week whose story hasn't been shown on this phone, once nothing else is on screen. Its story is the
    /// one worked out from the trip's record, so it matches what everyone else on the trip sees.
    private func showFriendOver() {
        guard story == nil, !waiting, !showAdd, !showEdit, !showSaga, let next = EventLog.popPendingOver() else { return }
        let entry: SagaEntry
        if let key = next.key {
            guard let t = allTrips.first(where: { $0.id.uuidString == next.scope }),
                  let found = Saga.entries(for: t).first(where: { $0.key == key }) else { return showFriendOver() }  // undone since
            entry = found
        } else {
            // Queued by an older build (or a debug flag): no record to read, so tell the first chapter of its run.
            let good = next.over <= 0
            entry = SagaEntry(key: "pending", outcome: good ? .good : .over, number: 1, amount: abs(next.over),
                              from: next.from, to: next.to, before: 0, after: good ? 1 : -1, history: nil)
        }
        if entry.outcome == .over {
            withAnimation { story = entry }
        } else {
            // Under budget: the bananas rain first, then the happy banana and its story.
            waiting = true
            rainID += 1
            Task {
                try? await Task.sleep(for: .seconds(4))
                waiting = false
                withAnimation { story = entry }
            }
        }
    }

    private func tripMenu(_ current: Trip) -> some View {
        VStack(spacing: 6) {
            Menu {
                ForEach(trips) { t in
                    Button { tripID = t.persistentModelID } label: {
                        Text(t.name)
                        if t.persistentModelID == current.persistentModelID { Image(systemName: "checkmark") }
                    }
                }
                Divider()
                Button { showNewTrip = true } label: { Label("New trip", systemImage: "plus") }
            } label: {
                HStack {
                    Label("Trip", systemImage: "airplane")
                    Spacer()
                    Text(current.name).foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
                .padding(14).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            }
            .buttonStyle(.plain)
            if let label = EventLog.sharingLabel(current) {
                Label(label, systemImage: "person.2.fill").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
            }
        }
    }
}

/// The trip's spending against the plan, for the span chosen at the top: each week, each month, or the whole trip.
private struct BudgetProgress: View {
    let trip: Trip
    let plan: BudgetPlan
    @AppStorage("hidePrepaid") private var hidePrepaid = false
    @State private var scope = ReportScope.week
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmClose = false
    @State private var tick = 0
    @State private var openID: Date?

    private var limited: [String] {
        Categories.all.map(\.name).filter { (plan.categories[$0] ?? 0) > 0 && !(hidePrepaid && ["Flights", "Lodging"].contains($0)) }
    }

    private func label(_ b: TripBucket) -> String {
        scope == .week ? range(b.from, b.to) : b.id.formatted(.dateTime.month(.wide).year().locale(Lang.locale))
    }

    /// The week or month that today falls in.
    private func isCurrent(_ b: TripBucket) -> Bool { b.from <= Date() && Date() < b.to.addingTimeInterval(86400) }

    var body: some View {
        if trip.isDeleted { Color.clear } else {
            let buckets = scope == .trip ? [] : trip.buckets(scope)
            VStack(spacing: 16) {
                Picker("Scope", selection: $scope) {
                    Text("Week").tag(ReportScope.week)
                    Text("Month").tag(ReportScope.month)
                    Text("Trip").tag(ReportScope.trip)
                }
                .pickerStyle(.segmented)
                if scope == .trip {
                    card(title: trip.name, subtitle: tripRange(trip), from: trip.start, to: trip.lastDay,
                         spent: trip.total,
                         byCategory: Dictionary(grouping: trip.members, by: \.category)
                            .mapValues { $0.reduce(0) { $0 + $1.usdAmount } })
                } else if buckets.isEmpty {
                    Text("This trip hasn't started.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(buckets) { b in
                    if !isCurrent(b), b.id == buckets.first(where: { !isCurrent($0) })?.id {
                        Text(scope == .week ? "Past weeks" : "Past months")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Capsule().fill(Theme.card))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    card(title: label(b), subtitle: isCurrent(b) ? (scope == .week ? tr("This week") : tr("This month")) : tr("Past"),
                         from: b.from, to: b.to, spent: b.total,
                         byCategory: Dictionary(uniqueKeysWithValues: b.cats.map { ($0.name, $0.total) }),
                         accessory: isCurrent(b) && scope == .week ? AnyView(closeChip(b)) : nil, chevron: true)
                    .contentShape(Rectangle())
                    .onTapGesture { openID = b.id }      // a plain tap gesture, so the Close week button inside still works
                }
            }
            .onAppear { closeFinishedWeeks() }
            .onChange(of: scenePhase) { _, p in if p == .active { closeFinishedWeeks() } }
            .navigationDestination(isPresented: Binding(get: { openID != nil }, set: { if !$0 { openID = nil } })) {
                if let b = buckets.first(where: { $0.id == openID }) { BucketExpensesView(trip: trip, bucket: b, title: label(b)) }
            }
        }
    }

    /// Close week for the current week; once closed it can be undone until the week ends.
    @ViewBuilder private func closeChip(_ b: TripBucket) -> some View {
        let key = EventLog.weekKey(trip, from: b.from)
        let closing = { _ = tick; return EventLog.isClosing(key) }()
        let closed = { _ = tick; return EventLog.isWeekClosed(trip, key: key) }()
        Button { if closed { EventLog.reopenWeek(trip, key: key); tick += 1 } else { confirmClose = true } } label: {
            Group {
                if closing {
                    HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Closing…") }
                } else {
                    Label(closed ? "Undo close" : "Close week", systemImage: closed ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill")
                }
            }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Theme.accent)).foregroundStyle(Theme.deepGreen)
        }
        .buttonStyle(.plain)
        .disabled(closing)
        .confirmationDialog("Are you ready to close this week's budget?", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Close week") {
                guard plan.monthly > 0 else { return }
                let (spent, allowed) = figures(spent: b.total, from: b.from, to: b.to).total
                Task {
                    async let done: Void = EventLog.closeWeek(trip, key: key, from: b.from, to: b.to, over: spent - allowed)
                    try? await Task.sleep(for: .milliseconds(50))
                    tick += 1           // shows "Closing…" while the history passage is fetched
                    await done
                    tick += 1
                }
            }
            Button("Not yet", role: .cancel) {}
        } message: { Text("You can undo this until the week ends.") }
    }

    /// A week that has ended closes itself, once, for everyone on the trip: over budget starts the next chapter.
    private func closeFinishedWeeks() {
        guard plan.monthly > 0, !trip.isDeleted else { return }
        let today = Calendar.current.startOfDay(for: Date())
        let ended = trip.buckets(.week).filter { $0.to < today }.sorted { $0.from < $1.from }
        let due = ended.filter { !EventLog.isWeekClosed(trip, key: EventLog.weekKey(trip, from: $0.from)) }
        guard !due.isEmpty, !EventLog.backfilling.contains(trip.id) else { return }
        let newest = ended.last?.from
        EventLog.backfilling.insert(trip.id)
        Task {
            defer { EventLog.backfilling.remove(trip.id) }
            // Oldest first, so places take turns in order. Only the most recent finished week pops up; the rest go
            // straight into the library.
            for b in due {
                let (spent, allowed) = figures(spent: b.total, from: b.from, to: b.to).total
                await EventLog.closeWeek(trip, key: EventLog.weekKey(trip, from: b.from), from: b.from, to: b.to,
                                         over: spent - allowed, announce: b.from == newest)
            }
            tick += 1
        }
    }

    /// What a period shows. With pre-paid trip expenses hidden, they come out of what was spent, and the budget shrinks
    /// by the same amount: a trip's budget is cut by everything pre-paid for the whole trip, and each period gets its
    /// share of what remains. If the pre-paid amount already exceeds the trip's budget, nothing is left to spend.
    private func figures(spent: Double, from: Date, to: Date) -> (total: (Double, Double), prepaid: Double, factor: Double) {
        let allowed = plan.allowance(plan.monthly, from: from, to: to)
        guard hidePrepaid else { return ((spent, allowed), 0, 1) }
        let hidden = trip.prepaid(from: from, to: to).total
        let tripBudget = plan.allowance(plan.monthly, from: trip.start, to: trip.lastDay)
        let tripPrepaid = trip.prepaid(from: trip.start, to: trip.lastDay).total
        let factor = tripBudget > 0 ? max(tripBudget - tripPrepaid, 0) / tripBudget : 1
        return ((max(spent - hidden, 0), allowed * factor), hidden, factor)
    }

    private func card(title: String, subtitle: String?, from: Date, to: Date, spent: Double,
                      byCategory: [String: Double], note: String? = nil, accessory: AnyView? = nil,
                      chevron: Bool = false) -> some View {
        let f = figures(spent: spent, from: from, to: to)
        let hiddenByCategory = hidePrepaid ? trip.prepaid(from: from, to: to).byCategory : [:]
        return VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if let accessory { accessory }
                if chevron { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
            }
            if let note { Text(note).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
            if plan.monthly > 0 {
                meter(spent: f.total.0, limit: f.total.1, label: tr("Total"))
                if f.prepaid > 0 {
                    Text(tr("Not counting %@ of flights, lodging and whole-trip expenses", usd(f.prepaid)))
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ForEach(limited, id: \.self) { name in
                let info = Categories.info(name)
                meter(spent: max((byCategory[name] ?? 0) - (hiddenByCategory[name] ?? 0), 0),
                      limit: plan.allowance(plan.categories[name] ?? 0, from: from, to: to),
                      label: info.title, symbol: info.symbol, color: info.color)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .contentShape(Rectangle())
    }

    private func meter(spent: Double, limit: Double, label: String, symbol: String? = nil, color: Color = Theme.accent) -> some View {
        let over = spent > limit
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).foregroundStyle(color).frame(width: 22) }
                Text(label).font(.subheadline)
                Spacer()
                Text("\(usd(spent)) / \(usd(limit))").font(.subheadline.monospacedDigit())
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(over ? Color.red : color)
                        .frame(width: g.size.width * min(spent / max(limit, 0.01), 1))
                }
            }
            .frame(height: 6)
            HStack {
                Spacer()
                Text(over ? tr("%@ over", usd(spent - limit)) : tr("%@ left", usd(limit - spent)))
                    .font(.caption).foregroundStyle(over ? Color.red : Color.secondary)
            }
        }
    }
}

/// The monthly amount and the category limits worth tracking, saved as they are typed.
struct BudgetSetup: View {
    @Binding var plan: BudgetPlan
    /// Set when the budget belongs to a shared trip rather than to this phone.
    var tripName: String?

    private var limited: [String] { Categories.all.map(\.name).filter { plan.categories[$0] != nil } }
    private var unused: [ExpenseCategory] { Categories.all.filter { plan.categories[$0.name] == nil } }

    private func limit(_ name: String) -> Binding<Double> {
        Binding(get: { plan.categories[name] ?? 0 }, set: { plan.categories[name] = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                HStack {
                    Text("Monthly budget")
                    Spacer()
                    AmountField(value: $plan.monthly).frame(width: 130)
                }
                .padding(14)
                ForEach(limited, id: \.self) { name in
                    let info = Categories.info(name)
                    Divider().padding(.leading, 14)
                    HStack(spacing: 10) {
                        Image(systemName: info.symbol).foregroundStyle(info.color).frame(width: 24)
                        Text(info.title)
                        Spacer()
                        AmountField(value: limit(name)).frame(width: 110)
                        Button { plan.categories[name] = nil } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(14)
                }
                Divider().padding(.leading, 14)
                Menu {
                    ForEach(unused) { c in
                        Button { plan.categories[c.name] = 0 } label: { Label(c.title, systemImage: c.symbol) }
                    }
                } label: {
                    Label("Add category budget", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(Theme.accent)
                }
                .disabled(unused.isEmpty)
                .padding(14)
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            Text(tripName.map { tr("This is the budget for %@. Everyone on the trip sees it, and anyone can change it.", $0) }
                 ?? tr("Applies to every trip. A longer or shorter trip gets its share of the month, so six weeks is about a month and a half."))
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        }
    }
}

/// A dollar amount typed as text; blank means no amount.
private struct AmountField: View {
    @Binding var value: Double
    @State private var text = ""

    var body: some View {
        HStack(spacing: 4) {
            Text("$").foregroundStyle(.secondary)
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.1)))
        .onAppear { text = format(value) }
        .onChange(of: text) { _, t in
            let cleaned = t.filter { $0.isNumber || $0 == "." || $0 == "," }
            if cleaned != t { text = cleaned; return }
            value = Double(cleaned.replacingOccurrences(of: ",", with: ".")) ?? 0
        }
    }

    private func format(_ v: Double) -> String {
        v == 0 ? "" : v.rounded() == v ? String(Int(v)) : String(v)
    }
}

/// "Under budget!!" pops up big, then bananas fall from the top of the screen to the bottom, each at its own spot, size, spin and speed.
private struct BananaRain: View {
    private static let lead = 1.3

    private struct Banana: Identifiable {
        let id: Int
        let x = Double.random(in: 0.02...0.98)
        let size = Double.random(in: 28...60)
        let spin = Double.random(in: -540...540)
        let tilt = Double.random(in: 0...360)
        let delay = Double.random(in: 0...3.8) + BananaRain.lead
        let duration = Double.random(in: 1.8...3.4)
    }

    private let bananas = (0..<80).map { Banana(id: $0) }
    @State private var fallen = false
    @State private var shown = false
    @State private var gone = false

    var body: some View {
        GeometryReader { g in
            Theme.deepGreen.opacity(0.8)
                .opacity(shown && !gone ? 1 : 0)
            ForEach(bananas) { b in
                Text("🍌").font(.system(size: b.size))
                    .rotationEffect(.degrees(b.tilt + (fallen ? b.spin : 0)))
                    .position(x: g.size.width * b.x, y: fallen ? g.size.height + 80 : -80)
                    .animation(.easeIn(duration: b.duration).delay(b.delay), value: fallen)
            }
            Text("Under budget!!")
                .font(.system(size: 72, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.yellow)
                .shadow(color: .black.opacity(0.6), radius: 8, y: 4)
                .multilineTextAlignment(.center).minimumScaleFactor(0.5)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(shown ? 1 : 0.2)
                .opacity(shown && !gone ? 1 : 0)
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) { shown = true }
            withAnimation(.easeOut(duration: 0.4).delay(Self.lead + 0.6)) { gone = true }
            fallen = true
        }
    }
}

/// The budget of one trip, shown in its Edit screen. A shared trip has a budget of its own that everyone on it sees and
/// can change; any other trip follows the monthly budget kept for the profile. Changes save as they are typed.
struct TripBudgetEditor: View {
    let trip: Trip
    @AppStorage("budgetPlans") private var plansJSON = ""
    @State private var pushTask: Task<Void, Never>?

    private var profileKey: String { trip.profile?.id.uuidString ?? "" }
    private var plans: [String: BudgetPlan] {
        plansJSON.data(using: .utf8).flatMap { try? JSONDecoder().decode([String: BudgetPlan].self, from: $0) } ?? [:]
    }
    private var current: BudgetPlan {
        if trip.usesTripPlan { return trip.tripPlan ?? plans[profileKey] ?? BudgetPlan() }
        return plans[profileKey] ?? BudgetPlan()
    }
    private var plan: Binding<BudgetPlan> {
        Binding(get: { current },
                set: { new in
                    guard new != current else { return }          // a field redrawing is not an edit
                    if trip.usesTripPlan {
                        trip.budgetJSON = (try? JSONEncoder().encode(new)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        let t = trip
                        pushTask?.cancel()                        // typing sets this on every keystroke; tell friends once, when it settles
                        pushTask = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_200_000_000)
                            if !Task.isCancelled { EventLog.publishBudget(t) }
                        }
                    } else {
                        var all = plans
                        all[profileKey] = new
                        plansJSON = (try? JSONEncoder().encode(all)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    }
                })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Budget").font(.headline).padding(.top, 8)
            BudgetSetup(plan: plan, tripName: trip.isShared ? trip.name : nil).id(trip.id)
        }
    }
}
