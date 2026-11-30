import AppKit
import Foundation

/// Checks GitHub for a newer build and installs it in place, keeping all your settings,
/// learned files and labels (they live outside the app, so replacing the app doesn't touch them).
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    struct Release: Decodable {
        let build: Int
        let version: String
        let notes: String
        let zip: String
    }

    enum State: Equatable {
        case idle, checking, upToDate, available, downloading, installing, failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var latest: Release?
    @Published var showSheet = false
    /// Which window shows the update sheet (so it doesn't pop up in every window).
    @Published private(set) var ownerID: UUID?
    private var windows: [UUID] = []

    func register(_ id: UUID) { if !windows.contains(id) { windows.append(id) } }
    func unregister(_ id: UUID) {
        windows.removeAll { $0 == id }
        if ownerID == id { ownerID = windows.first }
    }

    static let feedURL = URL(string: "https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/file-sorter-latest/latest.json")!

    nonisolated static var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }
    nonisolated static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var updateAvailable: Bool { latest.map { $0.build > Self.currentBuild } ?? false }

    /// Quietly checks at most once a day; `userInitiated` always checks and shows the result.
    func check(userInitiated: Bool, from window: UUID? = nil) {
        ownerID = window ?? ownerID.flatMap { windows.contains($0) ? $0 : nil } ?? windows.first
        let lastKey = "lastUpdateCheck"
        if !userInitiated, let last = UserDefaults.standard.object(forKey: lastKey) as? Date,
           Date().timeIntervalSince(last) < 6 * 3600 { return }
        if userInitiated { showSheet = true }
        state = .checking
        Task {
            do {
                var request = URLRequest(url: Self.feedURL, cachePolicy: .reloadIgnoringLocalCacheData)
                request.timeoutInterval = 20
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                    throw UpdateError("No update information found yet. If the GitHub repository is private, make it public so the app can download updates.")
                }
                let release = try JSONDecoder().decode(Release.self, from: data)
                latest = release
                UserDefaults.standard.set(Date(), forKey: lastKey)
                state = release.build > Self.currentBuild ? .available : .upToDate
            } catch {
                state = .failed(error.localizedDescription)
                if !userInitiated { state = .idle }
            }
        }
    }

    /// Used by the automated check on GitHub: update without any clicks, logging each step.
    func selfTest() {
        func log(_ s: String) { FileHandle.standardError.write(("updater: " + s + "\n").data(using: .utf8)!) }
        log("current build \(Self.currentBuild) at \(Bundle.main.bundleURL.path)")
        check(userInitiated: true)
        Task {
            for _ in 0..<60 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                switch state {
                case .available:
                    log("found build \(latest?.build ?? -1), installing")
                    install()
                    return
                case .upToDate: log("already up to date"); return
                case .failed(let e): log("FAILED: \(e)"); return
                default: continue
                }
            }
            log("FAILED: timed out")
        }
    }

    func install() {
        guard let latest, let zipURL = URL(string: latest.zip) else { return }
        let appURL = Bundle.main.bundleURL
        if appURL.path.contains("/AppTranslocation/") || appURL.path.hasPrefix("/Volumes/") {
            state = .failed("Move File Sorter into your Applications folder first (it's running from the disk image or a temporary location), then open it from there and update.")
            return
        }
        guard FileManager.default.isWritableFile(atPath: appURL.deletingLastPathComponent().path) else {
            state = .failed("Can't replace the app where it is (\(appURL.deletingLastPathComponent().path)) without an admin password. Move File Sorter into ~/Applications (the Applications folder inside your home folder) and update from there.")
            return
        }
        state = .downloading
        Task {
            do {
                let (download, _) = try await URLSession.shared.download(from: zipURL)
                state = .installing
                try await Task.detached { try Self.replaceApp(at: appURL, withZip: download) }.value
                Self.relaunch(appURL)
            } catch {
                state = .failed(error.localizedDescription)
                FileHandle.standardError.write("updater: FAILED: \(error.localizedDescription)\n".data(using: .utf8)!)
            }
        }
    }

    /// Unzips the new version next to the old one and swaps them.
    nonisolated private static func replaceApp(at appURL: URL, withZip zip: URL) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("FileSorterUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        try run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
        guard let newApp = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" }),
              Bundle(url: newApp)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError("The downloaded update wasn't a File Sorter app, so nothing was changed.")
        }
        // Not downloaded through a browser, but clear the flag anyway so macOS opens it normally.
        try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])

        // Stage it beside the old app (same disk), then swap in one step.
        let staged = appURL.deletingLastPathComponent().appendingPathComponent(".File Sorter update.app")
        try? fm.removeItem(at: staged)
        try fm.moveItem(at: newApp, to: staged)
        _ = try fm.replaceItemAt(appURL, withItemAt: staged)
    }

    /// Quits, then reopens the (new) app once this copy has fully exited.
    nonisolated private static func relaunch(_ appURL: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                       appURL.path, String(ProcessInfo.processInfo.processIdentifier)]
        try? p.run()
        DispatchQueue.main.async {
            NSApp.terminate(nil)
            // If something (like an open sheet) stops a normal quit, exit anyway.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { exit(0) }
        }
    }

    nonisolated private static func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw UpdateError("\(tool) failed (\(p.terminationStatus)).") }
    }
}

struct UpdateError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Earlier versions ran in the macOS sandbox, which kept settings and learned files in a
/// separate container. Copy them across once so nothing is lost.
enum SandboxMigration {
    static func run() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "migratedFromSandbox"), let id = Bundle.main.bundleIdentifier else { return }
        defer { defaults.set(true, forKey: "migratedFromSandbox") }
        let fm = FileManager.default
        let container = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Containers/\(id)/Data/Library")

        let prefs = container.appendingPathComponent("Preferences/\(id).plist")
        if let old = NSDictionary(contentsOf: prefs) as? [String: Any] {
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        let oldMemory = container.appendingPathComponent("Application Support/FileSorter/memory.json")
        let newDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FileSorter")
        let newMemory = newDir.appendingPathComponent("memory.json")
        if fm.fileExists(atPath: oldMemory.path) && !fm.fileExists(atPath: newMemory.path) {
            try? fm.createDirectory(at: newDir, withIntermediateDirectories: true)
            try? fm.copyItem(at: oldMemory, to: newMemory)
        }
    }
}
