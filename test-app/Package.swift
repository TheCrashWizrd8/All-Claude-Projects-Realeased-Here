// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "TestApp",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        // The main app.
        .library(name: "TestApp", targets: ["TestApp"]),
        // The extension holding the widgets and the Live Activity.
        .library(name: "TestAppWidget", targets: ["TestAppWidget"]),
    ],
    targets: [
        .target(name: "TestAppShared"),
        .target(name: "TestApp", dependencies: ["TestAppShared"]),
        .target(
            name: "TestAppWidget",
            dependencies: ["TestAppShared"],
            // Extensions start at NSExtensionMain, so nothing refers to our @main
            // code and the linker drops it all. Asking for _main keeps it.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_main"])]
        ),
    ],
    // Many of the system frameworks tested here call back on their own threads.
    swiftLanguageModes: [.v5]
)
