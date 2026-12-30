import AppKit
import SwiftUI
import VistaCore

/// `Vista --snapshot <folder>` renders the main window and each tab offscreen (light and dark) to PNG files and quits.
/// Used to review the UI on the build server without a screen. Nothing here runs in normal use.
enum Snapshot {
    static var folder: URL? {
        guard let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count else { return nil }
        return URL(fileURLWithPath: CommandLine.arguments[i + 1])
    }

    @MainActor
    static func render<V: View>(_ view: V, name: String, size: CGSize, dark: Bool, to dir: URL) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.sizingOptions = []          // keep the requested size instead of growing to the content's ideal size
        host.frame = CGRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        win.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        let out = dir.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png")
        try? rep.representation(using: .png, properties: [:])?.write(to: out)
        print("wrote \(out.lastPathComponent) \(Int(size.width))x\(Int(size.height))")
    }

    @MainActor
    static func run(engine: Engine) {
        guard let dir = folder else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Task { @MainActor in
            // Let thumbnails render and the demo beat start moving the meters.
            for _ in 0..<40 where engine.thumbnails.count < engine.show.presets.count {
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            engine.take(BuiltInPresets.named("forest-autumn-gold") ?? BuiltInPresets.all[0], seconds: 0)
            engine.go()
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            // The live preview is a Metal view, which cacheDisplay can't capture; save the actual output frame too.
            if let jpg = engine.previewJPEG(scale: 1) { try? jpg.write(to: dir.appendingPathComponent("output-frame.jpg")) }
            let full = CGSize(width: 1400, height: 860)
            for dark in [true, false] {
                for (i, name) in ["presets", "look", "audio", "modulation", "settings"].enumerated() {
                    render(MainView(tab: i).environmentObject(engine), name: "main-\(name)", size: full, dark: dark, to: dir)
                }
                render(CueEditor(cue: engine.show.cueList.cues.first ?? Cue(name: "Cue"), save: { _ in }, cancel: {}).environmentObject(engine),
                       name: "cue-editor", size: CGSize(width: 520, height: 560), dark: dark, to: dir)
            }
            engine.shutdown()
            exit(0)
        }
    }
}
