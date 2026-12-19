// swift-tools-version: 5.9
import PackageDescription

// SlayerKit — SLAYER AI ve SLAYER ORIGINS'in ortak yapay zekâ çekirdeği.
let package = Package(
    name: "SlayerKit",
    platforms: [.iOS("26.0")],
    products: [.library(name: "SlayerKit", targets: ["SlayerKit"])],
    targets: [.target(name: "SlayerKit", path: "Sources/SlayerKit")]
)
