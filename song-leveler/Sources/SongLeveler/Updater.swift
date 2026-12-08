import AppKit
import Foundation

/// Checks GitHub for a newer build and installs it in place. Settings, presets and the loudness cache
/// live outside the app bundle, so replacing the app never touches them.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    struct Release: Decodable { let build: Int; let version: String; let notes: String; let zip: String }
    enum State: Equatable { case idle, checking, upToDate, available, downloading, installing, failed(String) }

    @Published private(set) var state: State = .idle
    @Published private(set) var latest: Release?

    static let feedURL = URL(string: "https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/song-leveler-latest/latest.json")!

    nonisolated static var currentBuild: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }
    nonisolated static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
    var updateAvailable: Bool { latest.map { $0.build > Self.currentBuild } ?? false }

    func check() {
        state = .checking
        Task {
            do {
                var req = URLRequest(url: Self.feedURL, cachePolicy: .reloadIgnoringLocalCacheData); req.timeoutInterval = 20
                let (data, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, http.statusCode == 404 { throw UpdateError("No release published yet.") }
                let r = try JSONDecoder().decode(Release.self, from: data)
                latest = r
                state = r.build > Self.currentBuild ? .available : .upToDate
            } catch { state = .failed(error.localizedDescription) }
        }
    }

    /// Downloads the new app, swaps it in, and relaunches. Audio stops for a few seconds, so the operator confirms first.
    func install(stopAudio: @escaping () -> Void) {
        guard let latest, let zipURL = URL(string: latest.zip) else { return }
        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else { state = .failed("Updates only work from the installed app, not a development build."); return }
        if appURL.path.contains("/AppTranslocation/") || appURL.path.hasPrefix("/Volumes/") {
            state = .failed("Move Song Leveler into your Applications folder first, then open it from there and update."); return
        }
        guard FileManager.default.isWritableFile(atPath: appURL.deletingLastPathComponent().path) else {
            state = .failed("Can't replace the app in \(appURL.deletingLastPathComponent().path) without an admin password. Move it to ~/Applications and update from there."); return
        }
        state = .downloading
        Task {
            do {
                let (download, _) = try await URLSession.shared.download(from: zipURL)
                state = .installing
                try await Task.detached { try Self.replaceApp(at: appURL, withZip: download) }.value
                stopAudio()                                          // tells the watchdog this is a clean stop (no failover)
                Self.relaunch(appURL)
            } catch { state = .failed(error.localizedDescription) }
        }
    }

    nonisolated private static func replaceApp(at appURL: URL, withZip zip: URL) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("SongLevelerUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
        guard let newApp = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" }),
              Bundle(url: newApp)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError("The download wasn't a Song Leveler app, so nothing was changed.")
        }
        try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])
        let staged = appURL.deletingLastPathComponent().appendingPathComponent(".Song Leveler update.app")
        try? fm.removeItem(at: staged)
        try fm.moveItem(at: newApp, to: staged)
        _ = try fm.replaceItemAt(appURL, withItemAt: staged)           // atomic swap; the old copy stays intact if this fails
    }

    nonisolated private static func relaunch(_ appURL: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\" --args --autostart",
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
