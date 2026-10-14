import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(CurrencyStore.self) private var fx
    @State private var confirmDelete = false
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @Query(sort: \Trip.createdAt, order: .reverse) private var allTrips: [Trip]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @State private var renaming: Profile?
    @State private var renameText = ""
    @State private var showNew = false
    @State private var newName = ""
    @State private var pendingDelete: Profile?

    private var current: Profile? { profiles.active(activeID) }
    private var trips: [Trip] { allTrips.filter { $0.profile?.id == current?.id } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(profiles) { p in
                        Button { activeID = p.id.uuidString } label: {
                            HStack {
                                Text(p.name)
                                Spacer()
                                if p.id == current?.id { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                        .foregroundStyle(.white)
                        .contextMenu { Button("Rename") { renameText = p.name; renaming = p } }
                        .swipeActions(edge: .leading) { Button("Rename") { renameText = p.name; renaming = p }.tint(Theme.teal) }
                        .deleteDisabled(profiles.count <= 1)
                    }
                    .onDelete { idx in pendingDelete = idx.first.map { profiles[$0] } }
                    Button("New profile…") { newName = ""; showNew = true }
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
                if !trips.isEmpty {
                    Section {
                        ForEach(trips) { t in
                            LabeledContent(t.name, value: t.expenses.count == 1 ? tr("1 expense") : tr("%lld expenses", t.expenses.count))
                        }
                        .onDelete { $0.forEach { ctx.delete(trips[$0]) } }
                        Text("Swipe to delete a trip. Its expenses are kept.")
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
            .confirmationDialog("Delete every expense?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete all", role: .destructive) {
                    for e in current?.expenses ?? [] { ctx.delete(e) }
                }
            }
            .confirmationDialog("Delete profile?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let p = pendingDelete {
                        if p.id == current?.id { activeID = profiles.first { $0.id != p.id }?.id.uuidString ?? "" }
                        ctx.delete(p)
                    }
                    pendingDelete = nil
                }
            } message: { Text("Its expenses will be deleted.") }
            .alert("New profile", isPresented: $showNew) {
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Create") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    let p = Profile(name: name)
                    ctx.insert(p)
                    activeID = p.id.uuidString
                }
            }
            .alert("Rename profile", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $renameText)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let name = renameText.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { renaming?.name = name }
                }
            }
        }
    }
}
