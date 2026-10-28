import SwiftUI
import SwiftData

/// Spending limits per trip: one overall amount for the whole trip, each week or each month, plus optional limits
/// per category. Progress is shown for the weeks or months that have started.
struct BudgetView: View {
    @Environment(\.modelContext) private var ctx
    @Query private var allTrips: [Trip]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @State private var tripID: PersistentIdentifier?

    private var trips: [Trip] {
        allTrips.filter { $0.profile?.id == profiles.active(activeID)?.id }.sorted { $0.start > $1.start }
    }
    /// The chosen trip, else the one happening now, else the latest.
    private var trip: Trip? {
        trips.first { $0.persistentModelID == tripID } ?? trips.first(where: \.isActive) ?? trips.first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let trip {
                        tripMenu(trip)
                        BudgetEditor(trip: trip)
                    } else {
                        ContentUnavailableView("No trips yet", systemImage: "airplane",
                                               description: Text("Create a trip to start tracking expenses."))
                            .padding(24).frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                    }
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

/// Edits and charts one trip's budget. The Budget row is created the first time something is entered.
private struct BudgetEditor: View {
    let trip: Trip
    @Environment(\.modelContext) private var ctx

    private var budget: Budget? { trip.budget }
    private var period: String { budget?.period ?? "trip" }

    private func ensure() -> Budget {
        if let b = trip.budget { return b }
        let b = Budget()
        ctx.insert(b)
        b.trip = trip
        return b
    }

    private var amount: Binding<Double> {
        Binding(get: { budget?.amount ?? 0 }, set: { ensure().amount = $0 })
    }
    private var periodBinding: Binding<String> {
        Binding(get: { period }, set: { ensure().period = $0 })
    }
    private func limit(_ category: String) -> Binding<Double> {
        Binding(get: { budget?.categories[category] ?? 0 },
                set: { v in var c = ensure().categories; c[category] = v; ensure().categories = c })
    }
    private var limitedCategories: [String] {
        Categories.all.map(\.name).filter { budget?.categories[$0] != nil }
    }
    private var unusedCategories: [ExpenseCategory] {
        Categories.all.filter { budget?.categories[$0.name] == nil }
    }

    var body: some View {
        if trip.isDeleted { Color.clear } else {
            VStack(spacing: 16) {
                setup
                progress
            }
        }
    }

    // MARK: setup

    private var setup: some View {
        VStack(spacing: 0) {
            Picker("Budget period", selection: periodBinding) {
                Text("Trip").tag("trip")
                Text("Week").tag("week")
                Text("Month").tag("month")
            }
            .pickerStyle(.segmented).padding(14)
            Divider().padding(.leading, 14)
            HStack {
                Text(period == "trip" ? "Total budget" : period == "week" ? "Budget per week" : "Budget per month")
                Spacer()
                AmountField(value: amount).frame(width: 130)
            }
            .padding(14)
            ForEach(limitedCategories, id: \.self) { name in
                let info = Categories.info(name)
                Divider().padding(.leading, 14)
                HStack(spacing: 10) {
                    Image(systemName: info.symbol).foregroundStyle(info.color).frame(width: 24)
                    Text(info.title)
                    Spacer()
                    AmountField(value: limit(name)).frame(width: 110)
                    Button {
                        var c = ensure().categories; c[name] = nil; ensure().categories = c
                    } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
                .padding(14)
            }
            Divider().padding(.leading, 14)
            Menu {
                ForEach(unusedCategories) { c in
                    Button { var m = ensure().categories; m[c.name] = 0; ensure().categories = m } label: {
                        Label(c.title, systemImage: c.symbol)
                    }
                }
            } label: {
                Label("Add category budget", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(Theme.accent)
            }
            .disabled(unusedCategories.isEmpty)
            .padding(14)
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
    }

    // MARK: progress

    @ViewBuilder private var progress: some View {
        if let budget, budget.amount > 0 || budget.categories.values.contains(where: { $0 > 0 }) {
            if period == "trip" {
                progressCard(title: trip.name, subtitle: tripRange(trip), spent: trip.total,
                             spentByCategory: Dictionary(grouping: trip.members, by: \.category)
                                .mapValues { $0.reduce(0) { $0 + $1.usdAmount } },
                             budget: budget)
            } else {
                let scope: ReportScope = period == "week" ? .week : .month
                let buckets = trip.buckets(scope)
                if buckets.isEmpty {
                    Text("This trip hasn't started.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(buckets) { b in
                    progressCard(title: scope == .week ? range(b.from, b.to)
                                    : b.id.formatted(.dateTime.month(.wide).year().locale(Lang.locale)),
                                 subtitle: nil, spent: b.total,
                                 spentByCategory: Dictionary(uniqueKeysWithValues: b.cats.map { ($0.name, $0.total) }),
                                 budget: budget)
                }
            }
        } else {
            Text("Set an amount above to see how spending compares.")
                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func progressCard(title: String, subtitle: String?, spent: Double,
                              spentByCategory: [String: Double], budget: Budget) -> some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
            }
            if budget.amount > 0 { meter(spent: spent, limit: budget.amount, label: tr("Total")) }
            ForEach(Categories.all.map(\.name).filter { (budget.categories[$0] ?? 0) > 0 }, id: \.self) { name in
                meter(spent: spentByCategory[name] ?? 0, limit: budget.categories[name] ?? 0,
                      label: Categories.info(name).title, symbol: Categories.info(name).symbol,
                      color: Categories.info(name).color)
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
