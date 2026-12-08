import CryptoKit
import Foundation

public struct LibraryEntry: Codable {
    public var path: String
    public var size: Int
    public var mtime: Double
    public var fingerprint: String      // SHA-256 of size + first and last 1 MB: survives renames/moves, cheap on big videos
    public var lufs: Double
    public var peakDB: Double
    public var duration: Double
}

public struct ScanProgress {
    public var done: Int, total: Int
    public var measured: Int, cached: Int, failed: Int
    public var current: String
}

/// Measures every media file in the chosen folders and remembers the result per file.
/// Thread-safe: lookups can happen from the live path while a scan runs in the background.
public final class LoudnessLibrary {
    private let lock = NSLock()
    private var byPath: [String: LibraryEntry] = [:]
    private var byFingerprint: [String: LibraryEntry] = [:]
    private let cacheURL: URL
    public private(set) var failures: [String: String] = [:]

    public static var defaultCacheURL: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("SongLeveler")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("loudness-cache.json")
    }

    public init(cacheURL: URL = LoudnessLibrary.defaultCacheURL) {
        self.cacheURL = cacheURL
        if let d = try? Data(contentsOf: cacheURL), let e = try? JSONDecoder().decode([LibraryEntry].self, from: d) {
            for x in e { byPath[x.path] = x; byFingerprint[x.fingerprint] = x }
        }
    }

    public var count: Int { lock.lock(); defer { lock.unlock() }; return byPath.count }

    public func entry(forPath path: String) -> LibraryEntry? {
        lock.lock(); defer { lock.unlock() }
        return byPath[URL(fileURLWithPath: path).standardizedFileURL.path]
    }

    /// Entries whose file name (with or without extension) equals `name`, ignoring case, spaces at the ends and Unicode form.
    public func entries(matchingName name: String) -> [LibraryEntry] {
        func norm(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespaces).lowercased() }
        let want = norm(name)
        lock.lock(); defer { lock.unlock() }
        return byPath.values.filter {
            let file = URL(fileURLWithPath: $0.path)
            return norm(file.lastPathComponent) == want || norm(file.deletingPathExtension().lastPathComponent) == want
        }
    }

    /// Gain to apply so the file lands on `target`, limited to the leveler's boost/cut range. nil if the file is unknown.
    public func gainDB(forPath path: String, target: Double, maxBoost: Double, maxCut: Double) -> Double? {
        guard let e = entry(forPath: path) else { return nil }
        return min(maxBoost, max(-maxCut, target - e.lufs))
    }

    public static func fingerprint(of url: URL, size: Int) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        hasher.update(data: Data("\(size)".utf8))
        if let a = try? h.read(upToCount: 1 << 20) { hasher.update(data: a) }
        if size > 2 << 20 { try? h.seek(toOffset: UInt64(size - (1 << 20))); if let b = try? h.read(upToCount: 1 << 20) { hasher.update(data: b) } }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func mediaFiles(in folders: [URL]) -> [URL] {
        var out: [URL] = []
        for f in folders {
            guard let en = FileManager.default.enumerator(at: f, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { continue }
            for case let u as URL in en where FileLoudness.extensions.contains(u.pathExtension.lowercased()) { out.append(u.standardizedFileURL) }
        }
        return out.sorted { $0.path < $1.path }
    }

    /// Blocking scan; call from a background queue. Unchanged files (same fingerprint) are not re-measured.
    @discardableResult
    public func scan(folders: [URL], cancelled: @escaping () -> Bool = { false }, progress: ((ScanProgress) -> Void)? = nil) -> ScanProgress {
        let files = LoudnessLibrary.mediaFiles(in: folders)
        var p = ScanProgress(done: 0, total: files.count, measured: 0, cached: 0, failed: 0, current: "")
        lock.lock(); failures = [:]; lock.unlock()
        for url in files {
            if cancelled() { break }
            p.current = url.lastPathComponent
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let size = (attrs?[.size] as? Int) ?? 0, mtime = ((attrs?[.modificationDate] as? Date) ?? .distantPast).timeIntervalSince1970
            if let fp = LoudnessLibrary.fingerprint(of: url, size: size) {
                lock.lock(); let hit = byFingerprint[fp]; lock.unlock()
                if var h = hit {
                    h.path = url.path; h.mtime = mtime
                    lock.lock(); byPath[url.path] = h; lock.unlock()
                    p.cached += 1; p.done += 1; progress?(p); continue
                }
                do {
                    let m = try FileLoudness.measure(url: url)
                    let e = LibraryEntry(path: url.path, size: size, mtime: mtime, fingerprint: fp, lufs: m.lufs, peakDB: m.peakDB, duration: m.duration)
                    lock.lock(); byPath[url.path] = e; byFingerprint[fp] = e; lock.unlock()
                    p.measured += 1
                } catch {
                    lock.lock(); failures[url.path] = "\(error)"; lock.unlock()
                    p.failed += 1
                }
            } else { p.failed += 1 }
            p.done += 1; progress?(p)
        }
        save()
        return p
    }

    public func save() {
        lock.lock(); let all = Array(byPath.values); lock.unlock()
        if let d = try? JSONEncoder().encode(all) { try? d.write(to: cacheURL, options: .atomic) }
    }
}
