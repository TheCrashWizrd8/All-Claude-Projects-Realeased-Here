// swift-tools-version:5.9
import PackageDescription

// VistaCore is plain Swift (no Apple frameworks) so its checks also run on Linux.
// Everything that needs Metal, Core Audio, CoreMIDI or AppKit is macOS-only.
var targets: [Target] = [
    .target(name: "VistaCore"),
    // Offline checks that run without Xcode/XCTest: `swift run VistaCheck`
    .executableTarget(name: "VistaCheck", dependencies: ["VistaCore"]),
]
var products: [Product] = []

#if os(macOS)
targets += [
    .target(name: "CNDI", linkerSettings: [.linkedLibrary("dl")]),
    .target(name: "VistaRender", dependencies: ["VistaCore"]),
    .executableTarget(name: "Vista", dependencies: ["VistaCore", "VistaRender", "CNDI"]),
    // Renders every preset to PNG with Metal: `swift run VistaRenderCheck out/`
    .executableTarget(name: "VistaRenderCheck", dependencies: ["VistaCore", "VistaRender", "CNDI"]),
]
products.append(.executable(name: "Vista", targets: ["Vista"]))
#endif

let package = Package(
    name: "Vista",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
