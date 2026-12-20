// swift-tools-version: 5.9

// SLAYER AI — kişisel yapay zekâ asistanı. Bulut derlemesi için.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "SLAYER AI",
    platforms: [
        .iOS("26.0")
    ],
    products: [
        .iOSApplication(
            name: "SLAYER AI",
            targets: ["AppModule"],
            bundleIdentifier: "com.zihnicankabukcu.slayerai",
            teamIdentifier: "Q67D2ZZ94B",
            displayVersion: "6.0",
            bundleVersion: "1",
            appIcon: .asset("AppIcon"),
            accentColor: .presetColor(.cyan),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ],
            additionalInfoPlistContentFilePath: "BackgroundInfo.plist"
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
            exclude: ["BackgroundInfo.plist", "Health.entitlements"],
            swiftSettings: [
                .enableUpcomingFeature("BareSlashRegexLiterals")
            ]
        )
    ]
)
