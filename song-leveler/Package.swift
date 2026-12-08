// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SongLeveler",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "SongLeveler", targets: ["SongLeveler"]),
    ],
    targets: [
        .target(name: "CShim"),
        .target(name: "LevelerCore"),
        .target(name: "AudioIO", dependencies: ["CShim"]),
        .executableTarget(name: "SongLeveler", dependencies: ["LevelerCore", "AudioIO", "CShim", "LibraryKit", "ProPresenterKit", "WatchdogKit"]),
        .target(name: "LibraryKit", dependencies: ["LevelerCore"]),
        .executableTarget(name: "LibraryCheck", dependencies: ["LibraryKit", "LevelerCore"]),
        .target(name: "ProPresenterKit", dependencies: ["LibraryKit"]),
        .executableTarget(name: "ProPresenterCheck", dependencies: ["ProPresenterKit", "LibraryKit"]),
        // Feasibility probes (run on the real Mac, see docs/spike.md)
        .executableTarget(name: "RouteProbe", dependencies: ["AudioIO"]),
        .executableTarget(name: "UsbProbe"),
        .executableTarget(name: "TapProbe", dependencies: ["AudioIO"],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist", "-Xlinker", "Sources/TapProbe/Info.plist"])]),
        .target(name: "WatchdogKit", dependencies: ["CShim"]),
        .executableTarget(name: "SongLevelerWatchdog", dependencies: ["AudioIO", "CShim", "WatchdogKit"], path: "Sources/Watchdog"),
        .executableTarget(name: "WatchdogCheck", dependencies: ["WatchdogKit"]),
        // Offline DSP checks that run without Xcode/XCTest: `swift run LevelerCheck`
        .executableTarget(name: "LevelerCheck", dependencies: ["LevelerCore"]),
    ]
)
