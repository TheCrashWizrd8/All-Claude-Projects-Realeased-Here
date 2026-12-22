// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "TestBuddy",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "TestBuddy", targets: ["TestBuddy"]),
        // Adds "Test Buddy" to the share sheet.
        .library(name: "TestBuddyShare", targets: ["TestBuddyShare"]),
    ],
    targets: [
        .target(name: "TestBuddyShared"),
        .target(name: "TestBuddy", dependencies: ["TestBuddyShared"]),
        .target(
            name: "TestBuddyShare",
            dependencies: ["TestBuddyShared"],
            // iOS finds this class by name, so tell the linker to keep it.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_OBJC_CLASS_$_ShareViewController"])]
        ),
    ],
    swiftLanguageModes: [.v5]
)
