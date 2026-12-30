import Foundation

// Stand-ins for the two parts of the app that reach iCloud and Wikipedia, so the unit tests never touch the network.
// Only Package.swift compiles this file; the app has the real ones.

@MainActor final class CloudSync {
    static let shared = CloudSync()
    func prepareZone(for t: Trip) {}
    func stopSharing(tripID: String, role: String, zoneOwner: String) {}
}

enum PlaceStories {
    static func passage(for places: [TripPlace], week: Int, seed: String, avoid: Set<String>) async -> PlaceHistory? { nil }
}
