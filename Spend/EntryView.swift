import SwiftUI
import SwiftData

struct EntryView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Environment(CurrencyStore.self) private var fx

    let editing: Expense?

    @State private var amountText = ""
    @State private var currency = "USD"
    @State private var category = Categories.all[0].name
    @State private var note = ""
    @State private var date = Date()
    @State private var spread = false
    @State private var spreadDates: [SpreadDate] = []
    @State private var showCurrencies = false
    @State private var trip: Trip?
    @State private var showNewTrip = false
    @State private var newTripName = ""
    @Query(sort: \Trip.createdAt, order: .reverse) private var allTrips: [Trip]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @State private var loaded = false
    @FocusState private var amountFocused: Bool
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    init(editing: Expense? = nil) { self.editing = editing }

    private var currentProfile: Profile? { editing?.profile ?? profiles.active(activeID) }
    private var trips: [Trip] { allTrips.filter { $0.profile?.id == currentProfile?.id } }
    private var amount: Double { Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var rate: Double {
        if let editing, editing.currency == currency { return editing.rate }
        return fx.rate(for: currency)
    }
    private var usdValue: Double { amount / rate }
    private var chips: [String] {
        var c = Array(fx.recents.prefix(4))
        if !c.contains(currency) { c.insert(currency, at: 0) }
        return c
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    amountSection
                    currencySection
                    categorySection
                    TextField("Note (optional)", text: $note)
                        .padding(14).background(card)
                    tripRow
                    dateSection
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackground())
            .navigationTitle(editing == nil ? "New expense" : "Edit expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) { Text("Save").frame(maxWidth: .infinity) }
                    .buttonStyle(YellowButtonStyle())
                    .disabled(amount <= 0)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.bar)
            }
            .sheet(isPresented: $showCurrencies) {
                CurrencyPicker(selection: $currency).environment(fx)
            }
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
                        .fill(on ? c.color.opacity(0.35) : Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? c.color : .clear, lineWidth: 1.5))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var tripRow: some View {
        HStack {
            Text("Trip")
            Spacer()
            Menu {
                Button("None") { trip = nil }
                ForEach(trips) { t in Button(t.name) { trip = t } }
                Divider()
                Button("New trip…", systemImage: "plus") { newTripName = ""; showNewTrip = true }
            } label: {
                if let trip { Text(trip.name) } else { Text("None") }
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
        }
        .padding(14).background(card)
        .alert("New trip", isPresented: $showNewTrip) {
            TextField("Name", text: $newTripName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let name = newTripName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                let t = Trip(name: name)
                t.profile = currentProfile
                ctx.insert(t)
                trip = t
            }
        }
    }

    private var dateSection: some View {
        VStack(spacing: 0) {
            DatePicker("Date", selection: $date, displayedComponents: .date).padding(14)
            Divider().padding(.leading, 14)
            Toggle("Spread across dates", isOn: $spread.animation()).padding(14)
                .onChange(of: spread) { _, on in
                    if on && spreadDates.count < 2 {
                        spreadDates = [SpreadDate(date: date), SpreadDate(date: date.addingMonths(1))]
                    }
                }
            if spread {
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
            trip = e.trip
            spread = e.isSpread
            if e.isSpread { spreadDates = e.allocations.map(\.when).sorted().map { SpreadDate(date: $0) } }
        } else {
            currency = fx.lastUsed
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
        e.category = category; e.note = note; e.date = date; e.trip = trip
        if spread && spreadDates.count > 1 {
            let dates = spreadDates.map(\.date).sorted()
            for (d, part) in zip(dates, Allocator.split(usdTotal, into: dates.count)) {
                e.allocations.append(Allocation(monthStart: d.monthStart, usd: part, date: d))
            }
        } else {
            e.allocations.append(Allocation(monthStart: date.monthStart, usd: usdTotal, date: date))
        }
        fx.noteUsed(currency)
        dismiss()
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
