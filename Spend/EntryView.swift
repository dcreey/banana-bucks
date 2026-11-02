import SwiftUI
import SwiftData

struct EntryView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Environment(CurrencyStore.self) private var fx

    let editing: Expense?
    /// Trip the entry was opened from; picks a starting date inside it.
    let trip: Trip?
    /// Called after saving with the trip the expense landed in.
    var onSaved: (Trip) -> Void = { _ in }

    @State private var amountText = ""
    @State private var currency = "USD"
    @State private var category = Categories.all[0].name
    @State private var note = ""
    @State private var date = Date()
    @State private var spread = false
    @State private var spreadDates: [SpreadDate] = []
    @State private var showCurrencies = false
    @State private var showNewTrip = false
    @State private var spanTrip = false
    @State private var spanTripID: PersistentIdentifier?
    @State private var repeatChoice = ""
    @Query(sort: \Trip.createdAt, order: .reverse) private var allTrips: [Trip]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @State private var loaded = false
    @FocusState private var amountFocused: Bool
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    init(editing: Expense? = nil, trip: Trip? = nil, onSaved: @escaping (Trip) -> Void = { _ in }) {
        self.editing = editing; self.trip = trip; self.onSaved = onSaved
    }

    private var currentProfile: Profile? { editing?.profile ?? profiles.active(activeID) }
    private var trips: [Trip] { allTrips.filter { $0.profile?.id == currentProfile?.id } }
    private var amount: Double { Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var rate: Double {
        if let editing, editing.currency == currency { return editing.rate }
        return fx.rate(for: currency)
    }
    private var usdValue: Double { amount / rate }
    /// Every expense must belong to a trip, so saving needs the date (and each spread date) to fall inside one.
    private var tripForDate: Trip? {
        spanTrip ? trips.first { $0.persistentModelID == spanTripID } : trips.trip(on: date)
    }
    private var datesCovered: Bool {
        tripForDate != nil && (spanTrip || !spread || spreadDates.allSatisfy { trips.trip(on: $0.date) != nil })
    }
    private var chips: [String] {
        var c = Array(fx.recents.prefix(4))
        if !c.contains(currency) { c.insert(currency, at: 0) }
        return c
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    tripRow
                    amountSection
                    currencySection
                    TextField("Title", text: $note, prompt: Text(Categories.info(category).title))
                        .padding(14).background(card)
                    categorySection
                    dateSection
                    repeatSection
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackground())
            .navigationTitle(editing == nil ? "New expense" : "Edit expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CancelToolbarItem { dismiss() } }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) { Text("Save").frame(maxWidth: .infinity) }
                    .buttonStyle(YellowButtonStyle())
                    .disabled(amount <= 0 || !datesCovered)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.bar)
            }
            .sheet(isPresented: $showCurrencies) {
                CurrencyPicker(selection: $currency).environment(fx)
            }
            .sheet(isPresented: $showNewTrip) { TripEditor(trip: nil) }
            .onAppear(perform: load)
        }
    }

    private var card: some View { RoundedRectangle(cornerRadius: 12).fill(Theme.card) }

    private var amountSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(currency).font(.title3.weight(.medium)).foregroundStyle(.secondary)
                TextField("0", text: $amountText)
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .keyboardType(.decimalPad)
                    .focused($amountFocused)
                    .onChange(of: amountText) { _, v in
                        var seenSep = false
                        let cleaned = v.filter { ch in
                            if ch.isNumber { return true }
                            if (ch == "." || ch == ","), !seenSep { seenSep = true; return true }
                            return false
                        }
                        if cleaned != v { amountText = cleaned }
                    }
            }
            Text(currency == "USD" || amount <= 0 ? " " : "≈ \(usd(usdValue))")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(card)
    }

    private var currencySection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(chips, id: \.self) { code in
                    chip(code, selected: code == currency) { currency = code }
                }
                chip(tr("More…"), selected: false) { showCurrencies = true }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(selected ? Theme.yellow : Theme.card))
                .foregroundStyle(selected ? Theme.deepGreen : Color.white)
        }
        .buttonStyle(.plain)
    }

    private var categorySection: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(Categories.all) { c in
                let on = c.name == category
                Button { category = c.name } label: {
                    VStack(spacing: 6) {
                        Image(systemName: c.symbol).font(.title3)
                        Text(c.title).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(on ? c.color : Theme.card))
                    .foregroundStyle(on ? Theme.deepGreen : Color.white)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// The trip the chosen date falls into, or a prompt to create one: expenses can't exist outside a trip.
    @ViewBuilder private var tripRow: some View {
        if let t = tripForDate {
            tripMenu(label: t.name)
            if !datesCovered {
                Text("Every spread date must fall inside a trip.")
                    .font(.footnote).foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Label("No trip covers this date", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                Text("Expenses must belong to a trip. Pick a date inside a trip, or create one.")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button { showNewTrip = true } label: { Label("New trip", systemImage: "plus") }
                        .buttonStyle(YellowButtonStyle())
                    if !trips.isEmpty { tripMenu(label: tr("Choose trip")).fixedSize() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).background(card)
        }
    }

    /// Lists the profile's trips; picking one moves the date into that trip if it isn't already inside.
    private func tripMenu(label: String) -> some View {
        Menu {
            ForEach(trips.sorted { $0.start > $1.start }) { t in
                Button {
                    if spanTrip { spanTripID = t.persistentModelID } else { date = min(max(date, t.start), t.lastDay) }
                } label: {
                    Text("\(t.name) · \(tripRange(t))")
                    if t.persistentModelID == tripForDate?.persistentModelID { Image(systemName: "checkmark") }
                }
            }
        } label: {
            HStack {
                Label("Trip", systemImage: "airplane")
                Spacer()
                Text(label).foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14).background(card)
        }
        .buttonStyle(.plain)
    }

    /// Repeats make ordinary expenses on later dates, so they don't mix with either kind of spread. A generated copy
    /// can't repeat itself.
    @ViewBuilder private var repeatSection: some View {
        let isCopy = editing.map { $0.repeatRule == nil && $0.seriesID != nil } ?? false
        if !spread && !spanTrip && !isCopy {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Label("Repeat", systemImage: "repeat")
                    Spacer()
                    Picker("Repeat", selection: $repeatChoice) {
                        Text("Never").tag("")
                        ForEach(RepeatRule.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .labelsHidden()
                }
                .padding(14)
                if !repeatChoice.isEmpty {
                    Text("A copy is added on each occurrence, up to today and only while a trip covers the date.")
                        .font(.footnote).foregroundStyle(.secondary).padding([.horizontal, .bottom], 14)
                }
            }
            .background(card)
        }
    }

    private var dateSection: some View {
        VStack(spacing: 0) {
            Toggle("Spread across trip", isOn: $spanTrip.animation()).padding(14)
                .onChange(of: spanTrip) { _, on in
                    guard on else { return }
                    spread = false
                    repeatChoice = ""
                    if spanTripID == nil { spanTripID = (trips.trip(on: date) ?? trip ?? trips.first)?.persistentModelID }
                }
            if spanTrip {
                Divider().padding(.leading, 14)
                Text("Not tied to a day: split evenly across every day of the trip.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            } else {
                Divider().padding(.leading, 14)
                DatePicker("Date", selection: $date, displayedComponents: .date).padding(14)
                Divider().padding(.leading, 14)
                Toggle("Spread across dates", isOn: $spread.animation()).padding(14)
                    .onChange(of: spread) { _, on in
                        if on && spreadDates.count < 2 {
                            spreadDates = [SpreadDate(date: date), SpreadDate(date: date.addingMonths(1))]
                        }
                        if on { repeatChoice = "" }
                    }
            }
            if spread && !spanTrip {
                ForEach($spreadDates) { $item in
                    Divider().padding(.leading, 14)
                    HStack {
                        DatePicker("Date", selection: $item.date, displayedComponents: .date)
                        if spreadDates.count > 2 {
                            Button { spreadDates.removeAll { $0.id == item.id } } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                }
                Divider().padding(.leading, 14)
                Button {
                    let next = (spreadDates.map(\.date).max() ?? date).addingMonths(1)
                    spreadDates.append(SpreadDate(date: next))
                } label: { Label("Add date", systemImage: "plus") }
                    .buttonStyle(YellowButtonStyle())
                    .frame(maxWidth: .infinity).padding(14)
                Text("\(tr("%@ per date", usd(usdValue / Double(max(spreadDates.count, 1)))))")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.horizontal, .bottom], 14)
            }
        }
        .background(card)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let e = editing {
            amountText = e.amount.rounded() == e.amount ? String(Int(e.amount)) : String(e.amount)
            currency = e.currency
            category = e.category
            note = e.note
            date = e.date
            spread = e.isSpread
            spanTrip = e.spansTrip
            spanTripID = e.spansTrip ? e.trip?.persistentModelID : nil
            repeatChoice = e.repeatRule ?? ""
            if e.isSpread { spreadDates = e.allocations.map(\.when).sorted().map { SpreadDate(date: $0) } }
        } else {
            currency = fx.lastUsed
            spanTripID = trip?.persistentModelID
            if let trip, !trip.contains(date) { date = min(max(date, trip.start), trip.lastDay) }
            else if trips.trip(on: date) == nil, let t = trips.first { date = min(max(date, t.start), t.lastDay) }
            #if DEBUG
            if let a = UserDefaults.standard.string(forKey: "demoAmount") {
                amountText = a
                note = UserDefaults.standard.string(forKey: "demoNote") ?? ""
                if UserDefaults.standard.bool(forKey: "demoSpread") {
                    spread = true
                    spreadDates = [SpreadDate(date: date), SpreadDate(date: date.addingMonths(1)),
                                   SpreadDate(date: date.addingMonths(3))]
                }
                return
            }
            #endif
            amountFocused = true
        }
    }

    private func save() {
        let usdTotal = (usdValue * 100).rounded() / 100
        let e: Expense
        if let editing {
            e = editing
            e.allocations.forEach(ctx.delete)
            e.allocations = []
        } else {
            e = Expense(amount: amount, currency: currency, rate: rate, usdAmount: usdTotal,
                        category: category, note: note, date: date)
            ctx.insert(e)
            e.profile = currentProfile
        }
        e.amount = amount; e.currency = currency; e.rate = rate; e.usdAmount = usdTotal
        e.category = category; e.note = note
        if spanTrip, let t = tripForDate {
            e.spansTrip = true
            e.trip = t
            e.date = t.start
            e.allocations.append(Allocation(monthStart: t.start.monthStart, usd: usdTotal, date: t.start))
        } else {
            e.spansTrip = false
            e.trip = nil
            e.date = date
            if spread && spreadDates.count > 1 {
                let dates = spreadDates.map(\.date).sorted()
                for (d, part) in zip(dates, Allocator.split(usdTotal, into: dates.count)) {
                    e.allocations.append(Allocation(monthStart: d.monthStart, usd: part, date: d))
                }
            } else {
                e.allocations.append(Allocation(monthStart: date.monthStart, usd: usdTotal, date: date))
            }
        }
        applyRepeat(to: e)
        try? ctx.save()
        EventLog.recordSaved(e)
        fx.noteUsed(currency)
        if let t = tripForDate { onSaved(t) }
        RepeatEngine.run(ctx)
        dismiss()
    }

    /// Sets, changes or clears the repeat on the saved expense. Generated copies are left as they are.
    private func applyRepeat(to e: Expense) {
        let allowed = !spread && !spanTrip
        guard allowed, let rule = RepeatRule(rawValue: repeatChoice) else {
            if !(editing.map { $0.repeatRule == nil && $0.seriesID != nil } ?? false) { e.repeatRule = nil }
            return
        }
        if e.repeatRule != rule.rawValue {
            e.repeatRule = rule.rawValue
            e.seriesID = e.seriesID ?? UUID()
            e.repeatIndex = editing == nil ? 1 : RepeatEngine.nextIndex(for: rule, from: e.date)
        }
    }
}

struct SpreadDate: Identifiable {
    let id = UUID()
    var date: Date
}

struct CurrencyPicker: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @Environment(CurrencyStore.self) private var fx
    @State private var query = ""

    private var codes: [String] {
        let all = fx.allCodes
        guard !query.isEmpty else { return all }
        return all.filter {
            $0.localizedCaseInsensitiveContains(query)
                || (Lang.locale.localizedString(forCurrencyCode: $0) ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List(codes, id: \.self) { code in
                Button {
                    selection = code
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(code).font(.body.weight(.medium))
                            Text(Lang.locale.localizedString(forCurrencyCode: code) ?? "")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if code == selection { Image(systemName: "checkmark") }
                    }
                }
                .foregroundStyle(.primary)
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle("Currency")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}
