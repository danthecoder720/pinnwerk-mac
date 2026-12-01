// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Pinnwerk",
    platforms: [.macOS(.v26)],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "PinnwerkKit"),
        .executableTarget(
            name: "Pinnwerk",
            dependencies: ["PinnwerkKit"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        // Teilen-Menü (S-072): build.sh packt es als PinnwerkShare.appex in Contents/PlugIns.
        .executableTarget(
            name: "PinnwerkShare",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "PinnwerkKitTests", dependencies: ["PinnwerkKit"]),
    ]
)
