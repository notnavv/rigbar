// swift-tools-version:6.2
import PackageDescription

// One binary: launched normally it is the RigBar app (menu bar + window);
// launched with `mouse ...` or `kb ...` arguments it is the rigctl CLI.
let package = Package(
    name: "RigBar",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "RigBar",
            path: "Sources/RigBar",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("ApplicationServices"),
            ]
        )
    ]
)
