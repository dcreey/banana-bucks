import CloudKit
import SwiftUI
import UIKit

/// Receives the invite when someone taps a shared-trip link. SwiftUI apps only get this through a scene delegate.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    /// The app was already running.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Task { @MainActor in CloudSync.shared.received(invite: metadata) }
    }

    /// The link launched the app.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            Task { @MainActor in CloudSync.shared.received(invite: metadata) }
        }
    }
}

/// Talks to the system's share sheet for a trip.
private final class ShareCoordinator: NSObject, UICloudSharingControllerDelegate {
    let trip: Trip
    init(trip: Trip) { self.trip = trip }

    func itemTitle(for csc: UICloudSharingController) -> String? { trip.name }

    func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
        Task { @MainActor in CloudSync.shared.status = tr("Couldn't share the trip: %@", error.localizedDescription) }
    }

    func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
        Task { @MainActor in EventLog.leave(trip) }
    }
}

/// Sharing controls shown when editing a trip.
struct TripSharingSection: View {
    let trip: Trip
    @State private var busy = false
    @State private var confirm = false
    @State private var coordinator: ShareCoordinator?
    @AppStorage("shareName") private var shareName = ""
    @State private var nameDraft = ""
    private var cloud: CloudSync { CloudSync.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { if trip.isShared { present() } else { nameDraft = EventLog.displayName(in: trip.modelContext); confirm = true } } label: {
                HStack {
                    Label(trip.isShared ? "Manage sharing" : "Share with a friend", systemImage: "person.2.fill")
                    Spacer()
                    if busy { ProgressView() }
                    else if trip.cloudRole == "participant" { Text("Shared with you").font(.caption).foregroundStyle(.secondary) }
                    else if trip.isShared { Text("Shared").font(.caption).foregroundStyle(Theme.accent) }
                }
                .padding(14).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            }
            .buttonStyle(.plain)
            .disabled(busy)
            if !cloud.status.isEmpty {
                Text(cloud.status).font(.footnote).foregroundStyle(.red)
            } else if !trip.isShared {
                Text("Friends you invite can add their own expenses to this trip. Yours and theirs stay in sync through iCloud.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .alert(tr("Share “%@”?", trip.name), isPresented: $confirm) {
            TextField("Your name", text: $nameDraft)
            Button("Share") { saveName(); present() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every expense of yours dated within this trip will be shared with the people you invite, and theirs will show up here.")
        }
    }

    private func saveName() {
        let n = nameDraft.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { shareName = n }
    }

    private func present() {
        busy = true
        Task {
            defer { busy = false }
            do {
                let (share, container) = try await cloud.share(for: trip)
                let vc = UICloudSharingController(share: share, container: container)
                vc.availablePermissions = [.allowPrivate, .allowReadWrite]
                let c = ShareCoordinator(trip: trip)
                coordinator = c
                vc.delegate = c
                Self.topController()?.present(vc, animated: true)
            } catch {
                cloud.status = tr("Couldn't share the trip: %@", error.localizedDescription)
            }
        }
    }

    private static func topController() -> UIViewController? {
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
