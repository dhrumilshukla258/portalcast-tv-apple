// swift-tools-version: 6.0
import PackageDescription

// Foundation only: no UIKit, no networking stack, so it also builds and tests on Linux.
let package = Package(
    name: "PortalCastCore",
    platforms: [.tvOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "PortalCastCore", targets: ["PortalCastCore"]),
        // All that the Top Shelf extension links.
        .library(name: "PortalCastShelf", targets: ["PortalCastShelf"]),
    ],
    targets: [
        .target(name: "PortalCastShelf"),
        .target(name: "PortalCastCore", dependencies: ["PortalCastShelf"]),
        .testTarget(name: "PortalCastCoreTests", dependencies: ["PortalCastCore", "PortalCastShelf"], resources: [.copy("Fixtures")]),
    ]
)
