import AppKit
import SwiftUI

/// `SongLevelerWatchdog --snapshot <folder>` renders the watchdog window offscreen (light and dark) and quits. For UI review only.
enum Snapshot {
    static var folder: URL? {
        guard let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count else { return nil }
        return URL(fileURLWithPath: CommandLine.arguments[i + 1])
    }

    @MainActor
    static func render<V: View>(_ view: V, name: String, size: CGSize, dark: Bool, to dir: URL) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.frame = CGRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        win.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        let out = dir.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png")
        try? rep.representation(using: .png, properties: [:])?.write(to: out)
        print("wrote \(out.lastPathComponent)")
    }

    @MainActor
    static func run(model m: WatchdogModel) {
        guard let dir = folder else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            let size = CGSize(width: 560, height: 660)
            for dark in [false, true] {
                m.armed = false; m.failedOver = false; m.streamReady = false; m.m32Linked = false; m.heartbeatOK = false
                m.status = "OFF: watchdog inactive, will not touch the desk"
                render(WatchdogView().environmentObject(m), name: "watchdog-off", size: size, dark: dark, to: dir)
                m.armed = true; m.streamReady = true; m.m32Linked = true; m.heartbeatOK = true; m.heartbeatDetail = "beating"; m.status = "ON: watching"
                render(WatchdogView().environmentObject(m), name: "watchdog-on", size: size, dark: dark, to: dir)
                m.failedOver = true; m.heartbeatOK = false; m.heartbeatDetail = "app stopped beating"; m.status = "FAILED OVER: heartbeat stopped"
                m.log = ["2026-12-08T10:04:11Z watching: in BlackHole 2ch, out Scarlett 2i4 USB +0, M32 192.168.1.50", "2026-12-08T10:31:52Z FAILURE (heartbeat stopped): app stopped, passthrough opening", "2026-12-08T10:31:52Z M32 switched to backup pair, confirmed after 74 ms"]
                render(WatchdogView().environmentObject(m), name: "watchdog-failed", size: size, dark: dark, to: dir)
            }
            NSApp.terminate(nil)
        }
    }
}
