// swift-tools-version: 6.0
import PackageDescription

// Foundation only: no UIKit, no networking stack, so it also builds and tests on Linux.
let package = Package(
    name: "PortalCastCore",
    platforms: [.tvOS(.v18), .macOS(.v15)],
    products: [.library(name: "PortalCastCore", targets: ["PortalCastCore"])],
    targets: [
        .target(name: "PortalCastCore"),
        .testTarget(name: "PortalCastCoreTests", dependencies: ["PortalCastCore"], resources: [.copy("Fixtures")]),
    ]
)
