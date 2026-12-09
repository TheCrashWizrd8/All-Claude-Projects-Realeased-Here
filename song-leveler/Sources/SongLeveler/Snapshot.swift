import AppKit
import LevelerCore
import SwiftUI

/// `SongLeveler --snapshot <folder>` renders the app's windows offscreen (light and dark) to PNG files and quits.
/// Used to review the UI without a screen. Nothing here runs in normal use.
enum Snapshot {
    static var folder: URL? {
        guard let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count else { return nil }
        return URL(fileURLWithPath: CommandLine.arguments[i + 1])
    }

    @MainActor
    static func render<V: View>(_ view: V, name: String, size: CGSize? = nil, dark: Bool, to dir: URL, tab: Int? = nil) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let fit = host.fittingSize
        let s = size ?? CGSize(width: max(fit.width, 300), height: max(fit.height, 200))
        host.frame = CGRect(origin: .zero, size: s)
        let win = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        win.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        let out = dir.appendingPathComponent("\(name)\(tab.map { "-tab\($0)" } ?? "")-\(dark ? "dark" : "light").png")
        try? rep.representation(using: .png, properties: [:])?.write(to: out)
        print("wrote \(out.lastPathComponent) \(Int(s.width))x\(Int(s.height))")
    }

    @MainActor
    static func run(model: LevelerModel) {
        guard let dir = folder else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            for dark in [false, true] {
                model.running = false; model.message = nil; model.settings.bypass = true; model.meters = LevelerMeters(); model.nowPlaying = nil
                render(MainView().environmentObject(model).frame(width: 940, height: 640), name: "main-stopped", dark: dark, to: dir)
                var s = LevelerMeters(); s.inputPeak = 0.35; s.outputPeak = 0.3; s.shortTermLUFS = -18.4; s.gainDB = -3.2; s.limiterReductionDB = 0.8; s.silent = false
                model.meters = s; model.running = true; model.settings.bypass = false; model.nowPlaying = "Reckless Love: -3.2 dB applied (measured -14.8 LUFS)"
                render(MainView().environmentObject(model).frame(width: 940, height: 640), name: "main-running", dark: dark, to: dir)
                model.message = "Sample rate is not 48 kHz (in 44100, out 48000). Fix it in Audio MIDI Setup."
                render(MainView().environmentObject(model).frame(width: 940, height: 640), name: "main-warning", dark: dark, to: dir)
                let f = CGSize(width: 660, height: 480)
                render(AudioTab().environmentObject(model), name: "settings-audio", size: f, dark: dark, to: dir)
                render(SafetyTab().environmentObject(model), name: "settings-leveler", size: f, dark: dark, to: dir)
                render(ProPresenterTab().environmentObject(model), name: "settings-propresenter", size: f, dark: dark, to: dir)
                render(MixerTab().environmentObject(model), name: "settings-mixer", size: f, dark: dark, to: dir)
                render(TestsTab(d: model.diagnostics).environmentObject(model), name: "settings-tests", size: f, dark: dark, to: dir)
                render(GeneralTab().environmentObject(model), name: "settings-general", size: f, dark: dark, to: dir)
                render(MenuBarView().environmentObject(model).padding().frame(width: 260), name: "menubar", dark: dark, to: dir)
            }
            NSApp.terminate(nil)
        }
    }
}
