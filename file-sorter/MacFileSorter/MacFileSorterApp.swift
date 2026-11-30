import AppKit
import SwiftUI

@main
struct MacFileSorterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Always open a fresh main window instead of restoring old window state.
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        // Bring over settings and learned files from older (sandboxed) versions.
        SandboxMigration.run()
    }

    var body: some Scene {
        // Every window gets its own folder, scan, analysis and Undo (File › New Window, ⌘N).
        WindowGroup(id: "sorter") {
            SorterWindow()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
            }
        }
    }
}

/// One independent sorter. The first window remembers its folder between launches.
struct SorterWindow: View {
    @StateObject private var model = SorterModel(primary: SorterModel.claimPrimary())

    var body: some View {
        ContentView()
            .environmentObject(model)
            .frame(minWidth: 900, minHeight: 600)
            .navigationTitle(model.root?.lastPathComponent ?? "File Sorter")
            .sheet(isPresented: Binding(get: { updater.showSheet && updater.ownerID == model.id },
                                        set: { if !$0 { updater.showSheet = false } })) { UpdateSheet() }
            .onAppear {
                updater.register(model.id)
                if model.isPrimary { updater.check(userInitiated: false, from: model.id) }
            }
            .onDisappear { updater.unregister(model.id) }
    }
    @ObservedObject private var updater = Updater.shared
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.arguments.contains("--demo-two-windows") {
            // Automated check: open a second window, as File › New Window would.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                if let item = Self.newWindowMenuItem(in: NSApp.mainMenu), let action = item.action {
                    NSApp.sendAction(action, to: item.target, from: item)
                }
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--self-update-test") {
            Task { @MainActor in Updater.shared.selfTest() }
        }
        // Safety net: macOS occasionally starts the app without creating its window.
        // If there's still no window shortly after launch, open one (same as File › New Window).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { Self.ensureWindow() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { Self.ensureWindow() }
    }

    /// Clicking the Dock icon with no window open brings one back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { Self.ensureWindow() }
        return true
    }

    static func ensureWindow() {
        let hasWindow = NSApp.windows.contains { $0.isVisible && $0.canBecomeMain }
        guard !hasWindow else { return }
        if let item = newWindowMenuItem(in: NSApp.mainMenu), let action = item.action {
            NSApp.sendAction(action, to: item.target, from: item)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private static func newWindowMenuItem(in menu: NSMenu?) -> NSMenuItem? {
        for item in menu?.items ?? [] {
            if item.keyEquivalent == "n" && item.keyEquivalentModifierMask == .command && item.action != nil { return item }
            if let found = newWindowMenuItem(in: item.submenu) { return found }
        }
        return nil
    }
}
