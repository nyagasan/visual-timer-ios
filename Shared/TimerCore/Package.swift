// swift-tools-version:5.9
// Pure, platform-independent timer logic shared by the app, the widget
// extension and the unit tests. Foundation only — no UIKit/SwiftUI/ActivityKit —
// so `swift test` works on any Mac (and, in principle, on Linux).
import PackageDescription

let package = Package(
    name: "TimerCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "TimerCore", targets: ["TimerCore"]),
    ],
    targets: [
        .target(name: "TimerCore"),
        .testTarget(name: "TimerCoreTests", dependencies: ["TimerCore"]),
    ]
)
