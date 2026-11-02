import Foundation
import MultipeerConnectivity
import Observation
import SwiftData

/// Finds a friend's phone nearby over Bluetooth/Wi-Fi (no internet or account), connects, and exchanges the events of
/// the trips the two of you share. The merge rules live in `SyncCore`; this only moves messages.
@MainActor @Observable final class SyncManager: NSObject {
    static let shared = SyncManager()
    /// Must match NSBonjourServices in the app's Info.plist (`_bananabucks._tcp` and `_bananabucks._udp`).
    nonisolated static let serviceType = "bananabucks"

    struct Link { var deviceID: String?; var name: String }
    struct PendingInvite { let peer: MCPeerID; let handler: (Bool, MCSession?) -> Void }
    struct PendingOffer { let peer: MCPeerID; let deviceID: String; let from: String; let trip: TripSnap }

    private(set) var nearby: [MCPeerID] = []
    private var nearbyDevice: [MCPeerID: String] = [:]
    private(set) var links: [MCPeerID: Link] = [:]
    private(set) var invited: Set<MCPeerID> = []
    private(set) var offered: Set<String> = []          // "tripID|deviceID", waiting for an answer
    private(set) var isDiscovering = false
    var pendingInvite: PendingInvite?
    var pendingOffer: PendingOffer?
    var status = ""

    private var ctx: ModelContext?
    private var peerID: MCPeerID?
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var observing = false

    private let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; return e }()
    private let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970; return d }()

    func configure(_ ctx: ModelContext) {
        self.ctx = ctx
        guard !observing else { return }
        observing = true
        NotificationCenter.default.addObserver(forName: .syncEventRecorded, object: nil, queue: .main) { [weak self] n in
            guard let ev = n.object as? SyncEvent else { return }
            MainActor.assumeIsolated { self?.push(ev) }
        }
    }

    // MARK: Discovery and connection

    /// The people connected right now.
    /// People found nearby who are not already connected (a phone that relaunched can show up under its old id too).
    var available: [MCPeerID] {
        let connectedDevices = Set(links.values.compactMap(\.deviceID))
        return nearby.filter { links[$0] == nil && !(nearbyDevice[$0].map(connectedDevices.contains) ?? false) }
    }

    struct Connection: Identifiable { let peer: MCPeerID; let link: Link; var id: MCPeerID { peer } }
    var connected: [Connection] {
        links.map { Connection(peer: $0.key, link: $0.value) }.sorted { $0.link.name < $1.link.name }
    }

    func start(name: String) {
        let display = name.trimmingCharacters(in: .whitespaces).isEmpty ? "BananaBucks" : name
        if peerID?.displayName != display {
            teardown()
            let id = MCPeerID(displayName: display)
            peerID = id
            let s = MCSession(peer: id, securityIdentity: nil, encryptionPreference: .required)
            s.delegate = self
            session = s
        }
        guard let peerID, !isDiscovering else { return }
        let adv = MCNearbyServiceAdvertiser(peer: peerID, discoveryInfo: ["id": EventLog.deviceID], serviceType: Self.serviceType)
        adv.delegate = self
        adv.startAdvertisingPeer()
        advertiser = adv
        let br = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        br.delegate = self
        br.startBrowsingForPeers()
        browser = br
        isDiscovering = true
        status = ""
    }

    /// Stops looking for people; anyone already connected stays connected.
    func stopDiscovery() {
        advertiser?.stopAdvertisingPeer(); advertiser = nil
        browser?.stopBrowsingForPeers(); browser = nil
        nearby = []
        isDiscovering = false
    }

    private func teardown() {
        stopDiscovery()
        session?.disconnect()
        session = nil; peerID = nil
        links = [:]; invited = []; offered = []
        pendingInvite = nil; pendingOffer = nil
    }

    func invite(_ peer: MCPeerID) {
        guard let browser, let session else { return }
        invited.insert(peer)
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 30)
        status = tr("Waiting for %@…", peer.displayName)
    }

    func answerInvite(_ accept: Bool) {
        guard let p = pendingInvite else { return }
        p.handler(accept, accept ? session : nil)
        pendingInvite = nil
    }

    // MARK: Sharing a trip

    func isOffered(_ trip: Trip, to deviceID: String) -> Bool { offered.contains("\(trip.id.uuidString)|\(deviceID)") }

    func offer(_ trip: Trip, to peer: MCPeerID) {
        guard let deviceID = links[peer]?.deviceID else { return }
        offered.insert("\(trip.id.uuidString)|\(deviceID)")
        send(.offer(EventLog.snapshot(trip)), to: peer)
    }

    func answerOffer(_ accept: Bool) {
        guard let o = pendingOffer, let ctx else { return }
        pendingOffer = nil
        send(.offerReply(tripID: o.trip.id, accepted: accept), to: o.peer)
        guard accept else { return }
        let trip: Trip
        if let uuid = UUID(uuidString: o.trip.id), let have = ((try? ctx.fetch(FetchDescriptor<Trip>())) ?? []).first(where: { $0.id == uuid }) {
            trip = have
        } else {
            trip = Trip(name: o.trip.name, start: o.trip.startDate, end: o.trip.endDate)
            trip.id = UUID(uuidString: o.trip.id) ?? UUID()
            trip.createdAt = o.trip.createdAt
            let profiles = (try? ctx.fetch(FetchDescriptor<Profile>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
            trip.profile = profiles.active(UserDefaults.standard.string(forKey: "activeProfile") ?? "")
            ctx.insert(trip)
            try? ctx.save()
        }
        EventLog.startSharing(trip, with: o.deviceID)
        sendVectors(to: o.peer)
        status = tr("Sharing %@ with %@", trip.name, o.from)
    }

    // MARK: Messages

    private func send(_ m: SyncMessage, to peer: MCPeerID) {
        guard let session, session.connectedPeers.contains(peer), let data = try? encoder.encode(m) else { return }
        try? session.send(data, toPeers: [peer], with: .reliable)
    }

    private func sharedTrips(with deviceID: String) -> [Trip] {
        ((try? ctx?.fetch(FetchDescriptor<Trip>())) ?? []).filter { $0.sharedWith.contains(deviceID) }
    }

    /// Tells the friend what we already have of each trip we share with them, so they send only what we lack.
    private func sendVectors(to peer: MCPeerID) {
        guard let ctx, let device = links[peer]?.deviceID else { return }
        var out: [String: VersionVector] = [:]
        for t in sharedTrips(with: device) {
            out[t.id.uuidString] = SyncCore.vector(of: EventLog.events(scope: t.id.uuidString, in: ctx))
        }
        if !out.isEmpty { send(.vectors(out), to: peer) }
    }

    private func handle(_ m: SyncMessage, from peer: MCPeerID) {
        guard let ctx else { return }
        switch m {
        case .hello(let deviceID, let name):
            links[peer] = Link(deviceID: deviceID, name: name)
            invited.remove(peer)
            status = tr("Connected to %@", name)
            sendVectors(to: peer)
        case .offer(let snap):
            guard let link = links[peer], let device = link.deviceID else { return }
            pendingOffer = PendingOffer(peer: peer, deviceID: device, from: link.name, trip: snap)
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "autoAccept") { answerOffer(true) }
            #endif
        case .offerReply(let tripID, let accepted):
            guard let device = links[peer]?.deviceID else { return }
            offered.remove("\(tripID)|\(device)")
            guard accepted, let trip = ((try? ctx.fetch(FetchDescriptor<Trip>())) ?? []).first(where: { $0.id.uuidString == tripID }) else { return }
            EventLog.startSharing(trip, with: device)
            sendVectors(to: peer)
            status = tr("Sharing %@ with %@", trip.name, links[peer]?.name ?? "")
        case .vectors(let theirs):
            guard let device = links[peer]?.deviceID else { return }
            for t in sharedTrips(with: device) {
                guard let vec = theirs[t.id.uuidString] else { continue }
                let missing = SyncCore.missing(EventLog.events(scope: t.id.uuidString, in: ctx), given: vec)
                for chunk in stride(from: 0, to: missing.count, by: 100) {
                    send(.events(Array(missing[chunk..<min(chunk + 100, missing.count)])), to: peer)
                }
            }
        case .events(let events):
            let n = EventLog.apply(events, in: ctx)
            if n > 0 { status = tr("Received %lld changes from %@", n, links[peer]?.name ?? "") }
        }
    }

    /// A change was just recorded: pass it to every connected friend who shares that trip.
    private func push(_ ev: SyncEvent) {
        guard let trip = sharedTrips(withScope: ev.scope) else { return }
        for (peer, link) in links {
            if let d = link.deviceID, trip.sharedWith.contains(d) { send(.events([ev]), to: peer) }
        }
    }

    private func sharedTrips(withScope scope: String) -> Trip? {
        ((try? ctx?.fetch(FetchDescriptor<Trip>())) ?? []).first { $0.id.uuidString == scope }
    }
}

// MARK: - Multipeer delegates (called off the main thread)

extension SyncManager: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            switch state {
            case .connected:
                let hello = SyncMessage.hello(deviceID: EventLog.deviceID, name: self.peerID?.displayName ?? "")
                self.send(hello, to: peerID)
            case .notConnected:
                self.links[peerID] = nil
                self.invited.remove(peerID)
            case .connecting: break
            @unknown default: break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in
            guard let m = try? self.decoder.decode(SyncMessage.self, from: data) else { return }
            self.handle(m, from: peerID)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension SyncManager: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        Task { @MainActor in
            self.pendingInvite = PendingInvite(peer: peerID, handler: invitationHandler)
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "autoAccept") { self.answerInvite(true) }   // two-simulator testing
            #endif
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        Task { @MainActor in self.status = tr("Can't be found nearby: %@", error.localizedDescription) }
    }
}

extension SyncManager: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor in
            if !self.nearby.contains(peerID) { self.nearby.append(peerID) }
            self.nearbyDevice[peerID] = info?["id"]
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in self.nearby.removeAll { $0 == peerID }; self.nearbyDevice[peerID] = nil }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in self.status = tr("Can't look for people nearby: %@", error.localizedDescription) }
    }
}
