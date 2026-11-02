import SwiftUI
import SwiftData
import MultipeerConnectivity

/// Connect to a friend's phone nearby and share a trip with them. Both of you open this screen.
struct ShareView: View {
    @Query(sort: \Trip.startDate, order: .reverse) private var allTrips: [Trip]
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @AppStorage("shareName") private var name = ""
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @State private var sync = SyncManager.shared
    @State private var confirm: (trip: Trip, peer: MCPeerID)?

    private var trips: [Trip] { allTrips.filter { $0.profile?.id == profiles.active(activeID)?.id } }
    private var myName: String { name.isEmpty ? (profiles.active(activeID)?.name ?? "") : name }

    var body: some View {
        Form {
            Section {
                TextField("Your name", text: $name)
                    .onSubmit { sync.start(name: myName) }
                Text("Your friend sees this next to the expenses you share. Both of you open this screen to find each other.")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: { Text("Name").foregroundStyle(.white) }
            .listRowBackground(Theme.card)

            Section {
                if sync.available.isEmpty && sync.connected.isEmpty {
                    HStack { ProgressView(); Text("Looking for people nearby…").foregroundStyle(.secondary) }
                }
                ForEach(sync.connected) { c in
                    HStack {
                        Image(systemName: "person.crop.circle.fill").foregroundStyle(Theme.accent)
                        Text(c.link.name)
                        Spacer()
                        Text("Connected").font(.caption).foregroundStyle(Theme.accent)
                    }
                }
                ForEach(sync.available, id: \.self) { p in
                    Button { sync.invite(p) } label: {
                        HStack {
                            Image(systemName: "person.crop.circle").foregroundStyle(.secondary)
                            Text(p.displayName)
                            Spacer()
                            if sync.invited.contains(p) { ProgressView() } else { Text("Connect").foregroundStyle(Theme.accent) }
                        }
                    }
                    .foregroundStyle(.white)
                }
                if !sync.status.isEmpty { Text(sync.status).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Nearby").foregroundStyle(.white) }
            .listRowBackground(Theme.card)

            ForEach(sync.connected) { c in
                Section {
                    ForEach(trips) { t in tripRow(t, c.peer, c.link) }
                    if trips.isEmpty { Text("Create a trip first.").foregroundStyle(.secondary) }
                } header: { Text(tr("Share a trip with %@", c.link.name)).foregroundStyle(.white) }
                footer: {
                    Text("Expenses dated within a shared trip are shared too. Your friend's show up here marked with their name and can't be edited.")
                }
                .listRowBackground(Theme.card)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Sharing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.deepGreen.opacity(0.92), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .onAppear { sync.start(name: myName) }
        .onDisappear { sync.stopDiscovery() }
        .alert(tr("%@ wants to connect", sync.pendingInvite?.peer.displayName ?? ""),
               isPresented: Binding(get: { sync.pendingInvite != nil }, set: { if !$0 { sync.answerInvite(false) } })) {
            Button("Connect") { sync.answerInvite(true) }
            Button("Decline", role: .cancel) { sync.answerInvite(false) }
        }
        .alert(tr("%@ wants to share a trip", sync.pendingOffer?.from ?? ""),
               isPresented: Binding(get: { sync.pendingOffer != nil }, set: { if !$0 { sync.answerOffer(false) } })) {
            Button("Accept") { sync.answerOffer(true) }
            Button("Decline", role: .cancel) { sync.answerOffer(false) }
        } message: {
            if let o = sync.pendingOffer {
                Text(tr("“%@”, %@. Expenses dated in those days on this phone will be shared too.", o.trip.name,
                        range(o.trip.startDate, o.trip.endDate)))
            }
        }
        .confirmationDialog(tr("Share “%@”?", confirm?.trip.name ?? ""), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible) {
            Button("Share") { if let c = confirm { sync.offer(c.trip, to: c.peer) }; confirm = nil }
            Button("Cancel", role: .cancel) { confirm = nil }
        } message: {
            Text("Every expense of yours dated within this trip will be shared with your friend, and theirs will show up here.")
        }
    }

    @ViewBuilder private func tripRow(_ t: Trip, _ peer: MCPeerID, _ link: SyncManager.Link) -> some View {
        let device = link.deviceID ?? ""
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(t.name)
                Text(tripRange(t)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if t.sharedWith.contains(device) {
                Label("Shared", systemImage: "checkmark").font(.caption).foregroundStyle(Theme.accent)
            } else if sync.isOffered(t, to: device) {
                Text("Waiting…").font(.caption).foregroundStyle(.secondary)
            } else {
                Button("Share") { confirm = (t, peer) }.buttonStyle(.borderless).foregroundStyle(Theme.accent)
            }
        }
    }
}
