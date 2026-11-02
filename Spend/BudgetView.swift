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

/// Monthly budget for every trip: how the selected trip is doing overall, by week and by month, then the budget itself.
struct BudgetView: View {
    @Query private var allTrips: [Trip]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @AppStorage("budgetPlans") private var plansJSON = ""
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @State private var tripID: PersistentIdentifier?
    @State private var rainID = 0

    private var profileKey: String { profiles.active(activeID)?.id.uuidString ?? "" }
    private var trips: [Trip] {
        allTrips.filter { $0.profile?.id == profiles.active(activeID)?.id }.sorted { $0.start > $1.start }
    }
    /// The chosen trip, else the one happening now, else the latest.
    private var trip: Trip? {
        trips.first { $0.persistentModelID == tripID } ?? trips.first(where: \.isActive) ?? trips.first
    }

    private var plans: [String: BudgetPlan] {
        plansJSON.data(using: .utf8).flatMap { try? JSONDecoder().decode([String: BudgetPlan].self, from: $0) } ?? [:]
    }
    private var plan: Binding<BudgetPlan> {
        Binding(get: { plans[profileKey] ?? BudgetPlan() },
                set: { new in
                    var all = plans
                    all[profileKey] = new
                    plansJSON = (try? JSONEncoder().encode(all)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let trip {
                        tripMenu(trip)
                        if plan.wrappedValue.isEmpty {
                            Text("Set a monthly budget below to see how each trip compares.")
                                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                        } else {
                            BudgetProgress(trip: trip, plan: plan.wrappedValue, onUnderBudget: { rainID += 1 })
                        }
                    } else {
                        ContentUnavailableView("No trips yet", systemImage: "airplane",
                                               description: Text("Create a trip to start tracking expenses."))
                            .padding(24).frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                    }
                    BudgetSetup(plan: plan).id(profileKey)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackground())
            .navigationTitle("Budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.deepGreen.opacity(0.92), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .topBarLeading) { ProfileMenu() } }
            .overlay { if rainID > 0 { BananaRain().id(rainID) } }
        }
    }

    private func tripMenu(_ current: Trip) -> some View {
        Menu {
            ForEach(trips) { t in
                Button { tripID = t.persistentModelID } label: {
                    Text(t.name)
                    if t.persistentModelID == current.persistentModelID { Image(systemName: "checkmark") }
                }
            }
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
    }
}

/// The trip's spending against the plan: the whole trip first, then each week or month that has started.
private struct BudgetProgress: View {
    let trip: Trip
    let plan: BudgetPlan
    var onUnderBudget: () -> Void = {}
    @State private var scope = ReportScope.week
    @State private var closeNote: String?

    private var limited: [String] { Categories.all.map(\.name).filter { (plan.categories[$0] ?? 0) > 0 } }

    var body: some View {
        if trip.isDeleted { Color.clear } else {
            let buckets = trip.buckets(scope)
            VStack(spacing: 16) {
                if let current = trip.buckets(.week).first(where: { $0.from <= Date() && Date() < $0.to.addingTimeInterval(86400) }) {
                    card(title: tr("This week"), subtitle: range(current.from, current.to), from: current.from, to: current.to,
                         spent: current.total, byCategory: Dictionary(uniqueKeysWithValues: current.cats.map { ($0.name, $0.total) }))
                    closeWeekButton(current)
                }
                card(title: trip.name, subtitle: tripRange(trip), from: trip.start, to: trip.lastDay,
                     spent: trip.total,
                     byCategory: Dictionary(grouping: trip.members, by: \.category)
                        .mapValues { $0.reduce(0) { $0 + $1.usdAmount } })
                Picker("Scope", selection: $scope) {
                    Text("Week").tag(ReportScope.week)
                    Text("Month").tag(ReportScope.month)
                }
                .pickerStyle(.segmented)
                if buckets.isEmpty {
                    Text("This trip hasn't started.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(buckets) { b in
                    card(title: scope == .week ? range(b.from, b.to)
                            : b.id.formatted(.dateTime.month(.wide).year().locale(Lang.locale)),
                         subtitle: nil, from: b.from, to: b.to, spent: b.total,
                         byCategory: Dictionary(uniqueKeysWithValues: b.cats.map { ($0.name, $0.total) }))
                }
            }
        }
    }

    private func closeWeekButton(_ week: TripBucket) -> some View {
        let allowed = plan.allowance(plan.monthly, from: week.from, to: week.to)
        return VStack(spacing: 6) {
            Button {
                if plan.monthly > 0 && week.total <= allowed {
                    closeNote = tr("Under budget this week. Nice!")
                    onUnderBudget()
                } else {
                    closeNote = plan.monthly > 0 ? tr("Week closed. Over budget this time.") : tr("Set a monthly budget to see how the week went.")
                }
            } label: {
                Label("Close out the week", systemImage: "checkmark.circle.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.accent))
                    .foregroundStyle(Theme.deepGreen)
            }
            .buttonStyle(.plain)
            if let closeNote { Text(closeNote).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private func card(title: String, subtitle: String?, from: Date, to: Date, spent: Double,
                      byCategory: [String: Double]) -> some View {
        let allowed = plan.allowance(plan.monthly, from: from, to: to)
        return VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
            }
            if plan.monthly > 0 {
                meter(spent: spent, limit: allowed, label: tr("Total"))
            }
            ForEach(limited, id: \.self) { name in
                let info = Categories.info(name)
                meter(spent: byCategory[name] ?? 0, limit: plan.allowance(plan.categories[name] ?? 0, from: from, to: to),
                      label: info.title, symbol: info.symbol, color: info.color)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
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
private struct BudgetSetup: View {
    @Binding var plan: BudgetPlan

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
            Text("Applies to every trip. A longer or shorter trip gets its share of the month, so six weeks is about a month and a half.")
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
