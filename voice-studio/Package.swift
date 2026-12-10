// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "VoiceStudio",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "VoiceStudio", targets: ["VoiceStudio"])],
    targets: [
        .executableTarget(name: "VoiceStudio", path: "Sources/VoiceStudio"),
    ]
)
