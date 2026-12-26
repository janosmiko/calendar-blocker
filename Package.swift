// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "CalendarBlocker",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "CalendarBlocker", path: "Sources/CalendarBlocker"),
        .testTarget(name: "CalendarBlockerTests", dependencies: ["CalendarBlocker"], path: "Tests/CalendarBlockerTests"),
    ]
)
