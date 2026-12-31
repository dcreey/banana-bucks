import CloudKit
import Foundation
import Observation
import SwiftData
import UIKit

/// Shares trips between iCloud users and keeps them in sync in the background.
///
/// Each shared trip is a CloudKit zone in the owner's iCloud, shared zone-wide with the invited friends, who can read
/// and write it. What goes into the zone is the expense history (`SyncEvent` records). Two `CKSyncEngine`s do the
/// work: one for zones we own (private database) and one for zones shared with us (shared database). They track
/// what has been fetched with CloudKit's change tokens, upload our pending events, and wake the app when a friend
/// changes something.
@MainActor @Observable final class CloudSync {
    static let shared = CloudSync()
    nonisolated static let containerID = "iCloud.dev.dcreey.Spend"

    /// What to show on the sharing screen when something is not working.
    var status = ""
    /// A trip someone invited us to, waiting for us to accept or decline.
    var pendingInvite: CKShare.Metadata?

    private var ctx: ModelContext?
    private var started = false
    private var observing = false
    private var privateEngine: Engine?
    private var sharedEngine: Engine?
    nonisolated(unsafe) private var container: CKContainer { CKContainer(identifier: Self.containerID) }

    // MARK: Start

    func start(_ ctx: ModelContext) async {
        self.ctx = ctx
        guard !started else { return }
        EventLog.reapplySharedTrips(in: ctx)
        let c = container
        do {
            let account = try await c.accountStatus()
            guard account == .available else {
                status = tr("Sign in to iCloud in Settings to share trips.")
                return
            }
            EventLog.personID = try await c.userRecordID().recordName
        } catch {
            status = tr("iCloud isn't available: %@", error.localizedDescription)
            return
        }
        started = true
        status = ""
        privateEngine = Engine(database: c.privateCloudDatabase, key: "private", owner: self)
        sharedEngine = Engine(database: c.sharedCloudDatabase, key: "shared", owner: self)
        UIApplication.shared.registerForRemoteNotifications()
        if !observing {
            observing = true
            // Kept for the app's lifetime (added once, guarded by `observing`), so the returned token is never needed to remove it.
            // swiftlint:disable:next discarded_notification_center_observer
            NotificationCenter.default.addObserver(forName: .syncEventRecorded, object: nil, queue: .main) { [weak self] n in
                guard let ev = n.object as? SyncEvent else { return }
                MainActor.assumeIsolated { self?.enqueue(ev) }
            }
        }
        queueUnsentEvents()
        EventLog.seedBudgets(ctx)
        announceName()
        await refreshNames()
    }

    private func announceName() {
        guard let ctx else { return }
        EventLog.announceNameIfChanged((try? ctx.fetch(FetchDescriptor<Profile>())) ?? [])
    }

    /// Fetch and send right now, for the "Sync now" button and when the app comes forward.
    func syncNow() async {
        guard started else { return }
        announceName()
        for engine in [privateEngine, sharedEngine].compactMap({ $0 }) {
            try? await engine.engine.fetchChanges()
            try? await engine.engine.sendChanges()
        }
        await refreshNames()
    }

    // MARK: Zones

    private func trip(_ id: String) -> Trip? {
        ((try? ctx?.fetch(FetchDescriptor<Trip>())) ?? []).first { $0.id.uuidString == id }
    }

    func zoneID(for t: Trip) -> CKRecordZone.ID {
        zoneID(tripID: t.id.uuidString, role: t.cloudRole, zoneOwner: t.cloudZoneOwner)
    }

    private func zoneID(tripID: String, role: String, zoneOwner: String) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: tripID, ownerName: role == "participant" ? zoneOwner : CKCurrentUserDefaultName)
    }

    private func engine(for role: String) -> Engine? { role == "participant" ? sharedEngine : privateEngine }
    private func database(for role: String, in c: CKContainer) -> CKDatabase { role == "participant" ? c.sharedCloudDatabase : c.privateCloudDatabase }
    private func shareRecordID(in zone: CKRecordZone.ID) -> CKRecord.ID { CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone) }

    /// Our own trip is about to be shared: its zone has to exist before anything can be saved into it.
    func prepareZone(for t: Trip) {
        guard t.cloudRole == "owner", let engine = privateEngine?.engine else { return }
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID(for: t)))])
    }

    // MARK: Sending

    /// A shared trip's event was recorded: queue it for upload.
    private func enqueue(_ ev: SyncEvent) {
        guard started, let t = trip(ev.scope), t.isShared, let engine = engine(for: t.cloudRole)?.engine else { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(CKRecord.ID(recordName: ev.id, zoneID: zoneID(for: t)))])
    }

    /// After a relaunch: anything recorded but never uploaded (the app closed first) goes out now. Saving an event that
    /// is already in iCloud is harmless, so this can err on the side of sending.
    private func queueUnsentEvents() {
        guard let ctx else { return }
        for t in ((try? ctx.fetch(FetchDescriptor<Trip>())) ?? []) where t.isShared {
            prepareZone(for: t)
            for ev in EventLog.events(scope: t.id.uuidString, in: ctx) where ev.author == EventLog.deviceID { enqueue(ev) }
        }
    }

    /// The record for a queued event, looked up by its name ("author#seq").
    fileprivate func record(for id: CKRecord.ID) -> CKRecord? {
        guard let ctx else { return nil }
        let parts = id.recordName.split(separator: "#")
        guard parts.count == 2, let seq = Int(parts[1]) else { return nil }
        let author = String(parts[0])
        var d = FetchDescriptor<ExpenseEvent>(predicate: #Predicate { $0.author == author && $0.seq == seq })
        d.fetchLimit = 1
        return ((try? ctx.fetch(d))?.first?.wire)?.record(in: id.zoneID)
    }

    // MARK: Receiving

    fileprivate func received(_ events: [SyncEvent], zoneOwner: String) {
        guard let ctx else { return }
        let n = EventLog.apply(events, zoneOwner: zoneOwner, in: ctx)
        if n > 0 { status = ""; Task { await refreshNames() } }
    }

    /// A zone went away: the owner stopped sharing, or removed us. Everything stays on this phone, no longer shared.
    fileprivate func zoneGone(_ zone: CKRecordZone.ID) {
        guard let t = trip(zone.zoneName), t.isShared else { return }
        t.cloudRole = ""
        t.cloudZoneOwner = ""
        try? ctx?.save()
    }

    // MARK: Names

    /// Learns the iCloud names of the people on our shared trips from the shares themselves.
    func refreshNames() async {
        guard started, let ctx else { return }
        let c = container
        var names = EventLog.personNames
        for t in ((try? ctx.fetch(FetchDescriptor<Trip>())) ?? []) where t.isShared {
            let db = database(for: t.cloudRole, in: c)
            guard let share = try? await db.record(for: shareRecordID(in: zoneID(for: t))) as? CKShare else { continue }
            func full(_ p: CKShare.Participant) -> String? {
                let s = p.userIdentity.nameComponents.map { PersonNameComponentsFormatter.localizedString(from: $0, style: .default, options: []) }
                return s?.isEmpty == false ? s : nil
            }
            for p in share.participants {
                guard let name = full(p) else { continue }
                if let rid = p.userIdentity.userRecordID?.recordName { names[rid] = name }
                else if p.role == .owner, t.cloudRole == "participant" { names[t.cloudZoneOwner] = name }
            }
            if t.cloudRole == "owner" {
                // iCloud may not say which person is which; with exactly one other person it is unambiguous.
                let others = Set(EventLog.events(scope: t.id.uuidString, in: ctx).map(\.person)).subtracting([EventLog.personID])
                let unresolved = others.filter { names[$0] == nil }
                let named = share.participants.compactMap { $0.role != .owner ? full($0) : nil }
                if unresolved.count == 1, named.count == 1, let who = unresolved.first, let n = named.first { names[who] = n }
            }
        }
        if names != EventLog.personNames { EventLog.personNames = names }
    }

    // MARK: Sharing

    /// Creates (or finds) the iCloud share for a trip we own, ready for `UICloudSharingController`.
    func share(for t: Trip) async throws -> (CKShare, CKContainer) {
        let c = container
        let db = database(for: t.cloudRole, in: c)
        let zone = zoneID(for: t)
        if t.isShared, let existing = try? await db.record(for: shareRecordID(in: zone)) as? CKShare { return (existing, c) }
        _ = try await db.save(CKRecordZone(zoneID: zone))
        let share = CKShare(recordZoneID: zone)
        share[CKShare.SystemFieldKey.title] = t.name as CKRecordValue
        share.publicPermission = .none
        let result = try await db.modifyRecords(saving: [share], deleting: [])
        guard let saved = try result.saveResults[share.recordID]?.get() as? CKShare else { throw CKError(.unknownItem) }
        EventLog.startSharing(t)
        return (saved, c)
    }

    /// We are leaving, or stopping, a shared trip.
    func stopSharing(tripID: String, role: String, zoneOwner: String) {
        guard started else { return }
        let zone = zoneID(tripID: tripID, role: role, zoneOwner: zoneOwner)
        if role == "owner" {
            privateEngine?.engine.state.add(pendingDatabaseChanges: [.deleteZone(zone)])
        } else {
            let share = shareRecordID(in: zone)
            let db = container.sharedCloudDatabase
            Task { _ = try? await db.deleteRecord(withID: share) }
        }
    }

    /// The user tapped an invite link. Ask first, because joining shares their expenses dated in the trip's days.
    func received(invite: CKShare.Metadata) { pendingInvite = invite }

    func answerInvite(_ accept: Bool) {
        guard let md = pendingInvite else { return }
        pendingInvite = nil
        guard accept else { return }
        let c = container
        Task {
            do {
                try await c.accept(md)
                status = ""
                await syncNow()
            } catch {
                status = tr("Couldn't join the trip: %@", error.localizedDescription)
            }
        }
    }

    // MARK: Engines

    fileprivate final class Engine: CKSyncEngineDelegate, @unchecked Sendable {
        let key: String
        unowned let owner: CloudSync
        private(set) var engine: CKSyncEngine!

        init(database: CKDatabase, key: String, owner: CloudSync) {
            self.key = key
            self.owner = owner
            var config = CKSyncEngine.Configuration(database: database, stateSerialization: Self.loadState(key), delegate: self)
            config.automaticallySync = true
            engine = CKSyncEngine(config)
        }

        private static func stateURL(_ key: String) -> URL {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent("cloud-\(key).state")
        }

        private static func loadState(_ key: String) -> CKSyncEngine.State.Serialization? {
            (try? Data(contentsOf: stateURL(key))).flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
        }

        func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
            switch event {
            case .stateUpdate(let e):
                if let data = try? JSONEncoder().encode(e.stateSerialization) { try? data.write(to: Self.stateURL(key), options: .atomic) }
            case .accountChange(let e):
                await MainActor.run {
                    switch e.changeType {
                    case .signOut, .switchAccounts: owner.status = tr("The iCloud account changed. Sign back in to keep syncing.")
                    default: break
                    }
                }
            case .fetchedDatabaseChanges(let e):
                for d in e.deletions { await MainActor.run { owner.zoneGone(d.zoneID) } }
            case .fetchedRecordZoneChanges(let e):
                var byZone: [CKRecordZone.ID: [SyncEvent]] = [:]
                for m in e.modifications { if let ev = SyncEvent(record: m.record) { byZone[m.record.recordID.zoneID, default: []].append(ev) } }
                for (zone, events) in byZone { await MainActor.run { owner.received(events, zoneOwner: zone.ownerName) } }
            case .sentRecordZoneChanges(let e):
                for f in e.failedRecordSaves {
                    let id = f.record.recordID
                    switch f.error.code {
                    case .zoneNotFound:
                        syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: id.zoneID))])
                    case .serverRecordChanged, .permissionFailure, .unknownItem:
                        // Events never change, so "already there" means done. No permission means a read-only invite.
                        syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
                        if f.error.code == .permissionFailure {
                            await MainActor.run { owner.status = tr("You only have view access to this trip.") }
                        }
                    default: break          // network trouble and the like: the engine retries on its own
                    }
                }
            default: break
            }
        }

        func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
            let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
            guard !pending.isEmpty else { return nil }
            // Build the records on the main actor, where the database lives, before handing them to the batch.
            let ids: [CKRecord.ID] = pending.compactMap { if case .saveRecord(let id) = $0 { id } else { nil } }
            let records: [CKRecord.ID: CKRecord] = await MainActor.run {
                // The same event can be queued more than once; a plain dictionary literal would crash on that.
                Dictionary(ids.compactMap { id in owner.record(for: id).map { (id, $0) } }, uniquingKeysWith: { first, _ in first })
            }
            let sendable = pending.filter { if case .saveRecord(let id) = $0 { records[id] != nil } else { true } }
            // Queued events with no local copy can never be sent; forget them.
            syncEngine.state.remove(pendingRecordZoneChanges: pending.filter { if case .saveRecord(let id) = $0 { records[id] == nil } else { false } })
            return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: sendable) { records[$0] }
        }
    }
}
