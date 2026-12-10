import AppKit
import Foundation

/// Checks GitHub for a newer build and installs it in place (same approach as Song Leveler and File Sorter).
@MainActor
final class Updater {
    static let shared = Updater()

    struct Release: Decodable { let build: Int; let version: String; let notes: String; let zip: String }

    static let feedURL = URL(string: "https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/voice-studio-latest/latest.json")!

    nonisolated static var currentBuild: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }
    nonisolated static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }

    private var busy = false

    /// `silent` (the automatic check at launch) only speaks up when there is an update.
    func check(silent: Bool) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            var req = URLRequest(url: Self.feedURL, cachePolicy: .reloadIgnoringLocalCacheData); req.timeoutInterval = 20
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode == 404 { throw UpdateError("No release published yet.") }
            let r = try JSONDecoder().decode(Release.self, from: data)
            if r.build > Self.currentBuild {
                let a = NSAlert()
                a.messageText = "Voice Studio \(r.version) is available"
                a.informativeText = "You have \(Self.currentVersion).\n\n\(r.notes)\n\nInstalling restarts the app."
                a.addButton(withTitle: "Install and Restart"); a.addButton(withTitle: "Later")
                if a.runModal() == .alertFirstButtonReturn { await install(r) }
            } else if !silent {
                info("You're up to date", "Voice Studio \(Self.currentVersion) is the latest version.")
            }
        } catch { if !silent { info("Couldn't check for updates", error.localizedDescription) } }
    }

    private func install(_ r: Release) async {
        guard let zipURL = URL(string: r.zip) else { return }
        let appURL = Bundle.main.bundleURL
        let dir = appURL.deletingLastPathComponent().path
        guard appURL.pathExtension == "app" else { info("Can't update", "Updates only work from the installed app, not a development build."); return }
        if appURL.path.contains("/AppTranslocation/") || appURL.path.hasPrefix("/Volumes/") {
            info("Can't update yet", "Move Voice Studio into your Applications folder first, then open it from there and update."); return
        }
        guard FileManager.default.isWritableFile(atPath: dir) else {
            info("Can't update here", "Can't replace the app in \(dir) without an admin password. Move it to ~/Applications and update from there."); return
        }
        do {
            let (download, _) = try await URLSession.shared.download(from: zipURL)
            try await Task.detached { try Self.replaceApp(at: appURL, withZip: download) }.value
            Self.relaunch(appURL)
        } catch { info("Update failed", error.localizedDescription) }
    }

    private func info(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }

    nonisolated private static func replaceApp(at appURL: URL, withZip zip: URL) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("VoiceStudioUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
        guard let newApp = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" }),
              Bundle(url: newApp)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError("The download wasn't a Voice Studio app, so nothing was changed.")
        }
        try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])
        let staged = appURL.deletingLastPathComponent().appendingPathComponent(".Voice Studio update.app")
        try? fm.removeItem(at: staged)
        try fm.moveItem(at: newApp, to: staged)
        _ = try fm.replaceItemAt(appURL, withItemAt: staged)           // atomic swap; the old copy stays intact if this fails
    }

    nonisolated private static func relaunch(_ appURL: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                       appURL.path, String(ProcessInfo.processInfo.processIdentifier)]
        try? p.run()
        DispatchQueue.main.async { NSApp.terminate(nil); DispatchQueue.main.asyncAfter(deadline: .now() + 2) { exit(0) } }
    }

    nonisolated private static func run(_ tool: String, _ args: [String]) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        try p.run(); p.waitUntilExit()
        if p.terminationStatus != 0 { throw UpdateError("\(tool) failed (\(p.terminationStatus)).") }
    }
}

struct UpdateError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}
