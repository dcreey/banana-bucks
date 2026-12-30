// swift-tools-version:5.9
// Only for the unit tests: compiles the app's logic (no screens) for macOS, so `swift test` needs no simulator.
// The app itself is built from project.yml. A new logic file that a test needs must be added to `sources`.
import PackageDescription

let package = Package(
    name: "SpendLogic",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SpendLogic", path: ".",
                // "build" is a local Xcode output folder. SwiftPM reads resources from anywhere under `path`, so they are listed too.
                exclude: ["Tests/SpendTests", "build", "Spend/Assets.xcassets", "Spend/Localizable.xcstrings", "Spend/Info.plist",
                          "Spend/Spend.entitlements"],
                sources: ["Spend/BudgetMath.swift", "Spend/CloudRecords.swift", "Spend/CurrencyStore.swift", "Spend/EventLog.swift",
                          "Spend/Language.swift", "Spend/Models.swift", "Spend/SyncCore.swift", "Spend/Theme.swift",
                          "Tests/Support/Stubs.swift"]),
        .testTarget(name: "SpendTests", dependencies: ["SpendLogic"], path: "Tests/SpendTests"),
    ]
)
