import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VistaCore

@main
struct VistaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var engine = Engine.shared

    var body: some Scene {
        WindowGroup("Vista") {
            MainView()
                .environmentObject(engine)
                .frame(minWidth: 1180, minHeight: 720)
                .onAppear { Snapshot.run(engine: engine) }
        }
        .commands { VistaCommands(engine: engine) }
    }
}

extension Engine {
    static let shared = Engine(startRunning: true)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the updater so restarting into the new version doesn't stop at the "Quit Vista?" question.
    nonisolated(unsafe) static var skipQuitConfirmation = false
    private var activity: NSObjectProtocol?
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Live output: no App Nap, no idle display sleep, timers stay precise.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled, .latencyCritical],
                                                         reason: "Sending live video")
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Single-key shortcuts only when no text field is being edited and no modifier is held.
            if NSApp.keyWindow?.firstResponder is NSText { return event }
            guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return event }
            let code = event.keyCode, chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let shift = event.modifierFlags.contains(.shift)
            let handled = MainActor.assumeIsolated { AppDelegate.shortcut(code: code, chars: chars, shift: shift) }
            return handled ? nil : event
        }
    }

    @MainActor static func shortcut(code: UInt16, chars: String, shift: Bool) -> Bool {
        let e = Engine.shared
        if code == 49 { shift ? e.back() : e.go(); return true }          // space
        switch chars {
        case "b": e.perform(.blackout(nil)); return true
        case "f": e.perform(.freeze(nil)); return true
        default: return false
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Snapshot.folder != nil || Self.skipQuitConfirmation { return .terminateNow }
        let a = NSAlert()
        a.messageText = "Quit Vista?"
        a.informativeText = "The background stops for ProPresenter and anything else receiving it."
        a.addButton(withTitle: "Quit")
        a.addButton(withTitle: "Cancel")
        return a.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { Engine.shared.shutdown() }
    }
}

struct VistaCommands: Commands {
    @ObservedObject var engine: Engine

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Show") { engine.newShow() }.keyboardShortcut("n")
            Button("Open Show…") { ShowFiles.open(engine) }.keyboardShortcut("o")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save Show") { ShowFiles.save(engine, as: false) }.keyboardShortcut("s")
            Button("Save Show As…") { ShowFiles.save(engine, as: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
        }
        CommandMenu("Show") {
            Button("GO (Space)") { engine.go() }.keyboardShortcut(.return, modifiers: .command)
            Button("Back (Shift-Space)") { engine.back() }.keyboardShortcut(.delete, modifiers: .command)
            Divider()
            Button(engine.blackout ? "End Blackout (B)" : "Blackout (B)") { engine.perform(.blackout(nil)) }
            Button(engine.frozen ? "Unfreeze (F)" : "Freeze (F)") { engine.perform(.freeze(nil)) }
            Divider()
            Button("Add Cue From Screen") { engine.addCueFromScreen() }.keyboardShortcut("k")
            Button("Back to Top of Cue List") { engine.resetCues() }
        }
        CommandGroup(replacing: .help) {
            Button("Vista Guide") {
                NSWorkspace.shared.open(URL(string: "https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/tree/main/vista#readme")!)
            }
        }
    }
}

enum ShowFiles {
    static var type: UTType { UTType(filenameExtension: "vista", conformingTo: .json) ?? .json }

    @MainActor static func open(_ e: Engine) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [type, .json]
        p.allowsMultipleSelection = false
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try e.open(url) } catch { alert("Couldn't open that show", error.localizedDescription) }
    }

    @MainActor static func save(_ e: Engine, as saveAs: Bool) {
        if !saveAs, let url = e.showURL {
            do { try e.save(to: url) } catch { alert("Couldn't save the show", error.localizedDescription) }
            return
        }
        let p = NSSavePanel()
        p.allowedContentTypes = [type]
        p.nameFieldStringValue = e.show.name + ".vista"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try e.save(to: url) } catch { alert("Couldn't save the show", error.localizedDescription) }
    }

    @MainActor static func alert(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }
}
