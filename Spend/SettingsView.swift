import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(CurrencyStore.self) private var fx
    @State private var confirmDelete = false
    @State private var pendingTripDelete: Trip?
    @AppStorage("shareName") private var shareName = ""
    @AppStorage("hidePrepaid") private var hidePrepaid = false
    @AppStorage("personNames") private var namesJSON = ""
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @Query(sort: \Trip.createdAt, order: .reverse) private var allTrips: [Trip]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @State private var editing: Profile?
    @State private var showNew = false
    @State private var editingTrip: Trip?
    @State private var pendingDelete: Profile?

    private var current: Profile? { profiles.active(activeID) }
    private var trips: [Trip] { allTrips.filter { $0.profile?.id == current?.id } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(profiles) { p in
                        HStack {
                            ProfileAvatar(profile: p, size: 32)
                            Text(p.name)
                            Spacer()
                            if p.id == current?.id { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            Button { editing = p } label: { Image(systemName: "pencil.circle").font(.title3) }
                                .buttonStyle(.borderless).accessibilityLabel("Edit")
                        }
                        .foregroundStyle(.white)
                        .contentShape(Rectangle())
                        .onTapGesture { activeID = p.id.uuidString }
                        .contextMenu { Button("Edit") { editing = p } }
                        .swipeActions(edge: .leading) { Button("Edit") { editing = p }.tint(Theme.teal) }
                        .deleteDisabled(profiles.count <= 1)
                    }
                    .onDelete { idx in pendingDelete = idx.first.map { profiles[$0] } }
                    Button("New profile…") { showNew = true }
                        .buttonStyle(YellowButtonStyle())
                        .frame(maxWidth: .infinity)
                    Text("Each profile has its own expenses and trips.")
                        .font(.footnote).foregroundStyle(.secondary)
                } header: { Text("Profiles").foregroundStyle(.white) }
                .listRowBackground(Theme.card)
                Section {
                    Picker("Language", selection: $language) {
                        ForEach(AppLanguage.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                } header: { Text("Language").foregroundStyle(.white) }
                .listRowBackground(Theme.card)
                Section {
                    Toggle("Hide flights, lodging and whole-trip expenses", isOn: $hidePrepaid)
                    Text("Leaves flights, lodging and anything spread across a whole trip out of the budget screens, and lowers the budget by what they cost.")
                        .font(.footnote).foregroundStyle(.secondary)
                } header: { Text("Budget").foregroundStyle(.white) }
                .listRowBackground(Theme.card)
                Section {
                    AppIconPicker()
                } header: { Text("App icon").foregroundStyle(.white) }
                .listRowBackground(Theme.card)
                Section {
                    LabeledContent("Reporting currency", value: "USD")
                    LabeledContent("Exchange rates") {
                        Text(fx.updated.map { $0.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Lang.locale)) }
                             ?? tr("Built-in estimates"))
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await fx.refresh() }
                    } label: {
                        HStack {
                            Text("Refresh rates")
                            if fx.isRefreshing { ProgressView().tint(Theme.deepGreen) }
                        }
                    }
                    .buttonStyle(YellowButtonStyle())
                    .frame(maxWidth: .infinity)
                    .disabled(fx.isRefreshing)
                } header: { Text("Currency").foregroundStyle(.white) }
                .listRowBackground(Theme.card)
                Section {
                    TextField(current?.name ?? tr("Your name"), text: $shareName)
                    Text("Friends you share a trip with see this name next to your expenses.")
                        .font(.footnote).foregroundStyle(.secondary)
                } header: { Text("Your name").foregroundStyle(.white) }
                .listRowBackground(Theme.card)
                if !trips.isEmpty {
                    Section {
                        ForEach(trips) { t in
                            let n = t.members.count
                            Button { editingTrip = t } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(t.name)
                                        Spacer()
                                        Text(n == 1 ? tr("1 expense") : tr("%lld expenses", n)).foregroundStyle(.secondary)
                                    }
                                    if let label = EventLog.sharingLabel(t) {
                                        Label(label, systemImage: "person.2.fill").font(.caption).foregroundStyle(Theme.accent)
                                    }
                                    Text("\(t.start.formatted(.dateTime.month(.abbreviated).day().year().locale(Lang.locale))) – \(t.end.map { $0.formatted(.dateTime.month(.abbreviated).day().year().locale(Lang.locale)) } ?? tr("Ongoing"))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .foregroundStyle(.white)
                        }
                        .onDelete { pendingTripDelete = $0.first.map { trips[$0] } }
                        Text("Swipe to delete a trip and all of its expenses.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } header: { Text("Trips").foregroundStyle(.white) }
                    .listRowBackground(Theme.card)
                }
                Section {
                    Button("Delete all expenses", role: .destructive) { confirmDelete = true }
                    Text("Everything is stored on this device only. Rates come from open.er-api.com and are cached, so adding expenses works offline.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.deepGreen.opacity(0.92), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .confirmationDialog("Delete this trip and its expenses?",
                                isPresented: Binding(get: { pendingTripDelete != nil }, set: { if !$0 { pendingTripDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let t = pendingTripDelete { EventLog.deleteTrip(t, in: ctx) }
                    pendingTripDelete = nil
                }
            } message: { Text(pendingTripDelete?.deleteWarning ?? "") }
            .confirmationDialog("Delete every expense?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete all", role: .destructive) {
                    for e in current?.expenses ?? [] { EventLog.delete(e, in: ctx) }
                }
            }
            .confirmationDialog("Delete profile?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let p = pendingDelete {
                        if p.id == current?.id { activeID = profiles.first { $0.id != p.id }?.id.uuidString ?? "" }
                        for e in p.expenses { EventLog.delete(e, in: ctx) }
                        ctx.delete(p)
                    }
                    pendingDelete = nil
                }
            } message: { Text("Its expenses will be deleted.") }
            .sheet(isPresented: $showNew) { ProfileEditor(profile: nil) }
            .sheet(item: $editing) { ProfileEditor(profile: $0) }
            .sheet(item: $editingTrip) { TripEditor(trip: $0) }
        }
    }
}

/// The home-screen icon colour. Green is the app's own icon; the others are alternate icons.
private struct AppIconPicker: View {
    private struct Option: Identifiable {
        let id: String        // alternate icon name, "" for the default
        let title: LocalizedStringKey
        let preview: String
    }
    private let options = [
        Option(id: "", title: "Green", preview: "IconPreviewGreen"),
        Option(id: "AppIcon-Blue", title: "Blue", preview: "IconPreviewBlue"),
        Option(id: "AppIcon-Orange", title: "Orange", preview: "IconPreviewOrange"),
        Option(id: "AppIcon-Gray", title: "Gray", preview: "IconPreviewGray"),
    ]
    @State private var current = UIApplication.shared.alternateIconName ?? ""

    var body: some View {
        HStack(spacing: 12) {
            ForEach(options) { o in
                Button { choose(o) } label: {
                    VStack(spacing: 6) {
                        Image(o.preview).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(current == o.id ? Theme.accent : Color.white.opacity(0.15), lineWidth: current == o.id ? 3 : 1))
                        Text(o.title).font(.caption).foregroundStyle(current == o.id ? Theme.accent : .secondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }

    private func choose(_ o: Option) {
        guard o.id != current else { return }
        UIApplication.shared.setAlternateIconName(o.id.isEmpty ? nil : o.id) { error in
            if error == nil { current = o.id }
        }
    }
}
