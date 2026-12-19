// swift-tools-version: 5.9

// SLAYER ORIGINS — DOOM RPG. Bulut derlemesi için; Playgrounds'tan bu manifestin üzerine dışa aktarma.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "SLAYER ORIGINS",
    platforms: [
        .iOS("26.0")
    ],
    products: [
        .iOSApplication(
            name: "SLAYER ORIGINS",
            targets: ["AppModule"],
            bundleIdentifier: "com.zihnicankabukcu.slayerorigins",
            teamIdentifier: "Q67D2ZZ94B",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .asset("AppIcon"),
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ]
        )
    ],
    dependencies: [
        .package(path: "../../SlayerKit")
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            dependencies: [
                .product(name: "SlayerKit", package: "SlayerKit")
            ],
            path: ".",
            swiftSettings: [
                .enableUpcomingFeature("BareSlashRegexLiterals")
            ]
        )
    ]
)
