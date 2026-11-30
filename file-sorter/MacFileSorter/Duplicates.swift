import CryptoKit
import Foundation

/// Files that are the same, or look like older versions of each other, plus clutter
/// (empty files, Office lock files, unfinished downloads).
struct DuplicateReport {
    enum Kind: String { case identical = "Identical copies", versions = "Probably versions of the same file" }

    struct Group: Identifiable, Hashable {
        let kind: Kind
        /// Every file in the group; `keep` is the one we suggest keeping.
        let ids: [String]
        let keep: String
        var id: String { kind.rawValue + ":" + keep }
        var extras: [String] { ids.filter { $0 != keep } }
    }

    struct Clutter: Identifiable, Hashable {
        let fileID: String
        let reason: String
        var id: String { fileID }
    }

    var groups: [Group] = []
    var clutter: [Clutter] = []

    var identical: [Group] { groups.filter { $0.kind == .identical } }
    var versions: [Group] { groups.filter { $0.kind == .versions } }
    /// Extra identical copies: safe to set aside.
    var extraCopies: Set<String> { Set(identical.flatMap(\.extras)) }
    var isEmpty: Bool { groups.isEmpty && clutter.isEmpty }

    /// Only the parts that involve these files.
    func limited(to ids: Set<String>) -> DuplicateReport {
        DuplicateReport(groups: groups.compactMap { g in
                            let kept = g.ids.filter(ids.contains)
                            guard kept.count >= 2 else { return nil }
                            return Group(kind: g.kind, ids: kept, keep: kept.contains(g.keep) ? g.keep : kept[0])
                        },
                        clutter: clutter.filter { ids.contains($0.fileID) })
    }
}

enum DuplicateFinder {
    /// Content fingerprints, kept between scans so unchanged files aren't read twice.
    final class HashCache: @unchecked Sendable {
        private var store: [String: String] = [:]
        private let lock = NSLock()
        func get(_ key: String) -> String? { lock.lock(); defer { lock.unlock() }; return store[key] }
        func set(_ key: String, _ value: String) { lock.lock(); store[key] = value; lock.unlock() }
    }

    static func find(_ files: [IndexedFile], cache: HashCache = HashCache()) -> DuplicateReport {
        var report = DuplicateReport()
        let byID = Dictionary(files.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        // Clutter first; clutter isn't counted as a duplicate.
        var clutterIDs = Set<String>()
        for f in files {
            if let reason = clutterReason(f) {
                report.clutter.append(.init(fileID: f.id, reason: reason))
                clutterIDs.insert(f.id)
            }
        }

        // 1. Identical: same size, then same contents.
        var inIdentical = Set<String>()
        let bySize = Dictionary(grouping: files.filter { $0.size > 0 && !clutterIDs.contains($0.id) }, by: \.size)
        for (_, same) in bySize where same.count >= 2 {
            var byHash: [String: [IndexedFile]] = [:]
            for f in same {
                let key = f.id + "|" + f.contentKey
                let h = cache.get(key) ?? fingerprint(f.url, size: f.size)
                guard let h else { continue }
                cache.set(key, h)
                byHash[h, default: []].append(f)
            }
            for (_, copies) in byHash where copies.count >= 2 {
                let keep = original(copies)
                report.groups.append(.init(kind: .identical, ids: copies.map(\.id), keep: keep.id))
                inIdentical.formUnion(copies.map(\.id))
            }
        }

        // 2. Versions: the same name apart from "copy", "(1)", "v2", "final", "draft" …
        //    and (when we know) about the same thing.
        let candidates = files.filter { !inIdentical.contains($0.id) && !clutterIDs.contains($0.id) }
        let byStem = Dictionary(grouping: candidates) { stem($0.name) + "." + $0.url.pathExtension.lowercased() }
        for (key, same) in byStem where same.count >= 2 && key.count > 2 {
            // Plain repeated names in different folders (e.g. "notes.docx") need matching contents too.
            let marked = same.contains { stem($0.name) != plainStem($0.name) }
            let vectors = same.compactMap { $0.meta?.vector.flatMap(VectorCodec.decode) }
            var lowest: Float?
            if vectors.count == same.count {
                for i in vectors.indices { for j in vectors.indices where j > i {
                    lowest = min(lowest ?? 1, VectorCodec.similarity(vectors[i], vectors[j]))
                } }
            }
            if let lowest, lowest < 0.75 { continue } // same name, different contents
            guard marked || (lowest ?? 0) >= 0.9 else { continue }
            let newest = same.max { $0.modified < $1.modified }!
            report.groups.append(.init(kind: .versions, ids: same.map(\.id), keep: newest.id))
        }

        report.groups.sort {
            ($0.kind == .identical ? 0 : 1, byID[$0.keep]?.name ?? "") < ($1.kind == .identical ? 0 : 1, byID[$1.keep]?.name ?? "")
        }
        return report
    }

    /// The copy to keep: not named like a copy, then the oldest, then the shortest path.
    static func original(_ copies: [IndexedFile]) -> IndexedFile {
        copies.min { a, b in
            let ca = stem(a.name) != plainStem(a.name), cb = stem(b.name) != plainStem(b.name)
            if ca != cb { return !ca }
            if a.created != b.created { return a.created < b.created }
            return a.url.path.count < b.url.path.count
        }!
    }

    static func clutterReason(_ f: IndexedFile) -> String? {
        let name = f.name, ext = f.url.pathExtension.lowercased()
        if name.hasPrefix("~$") { return "Leftover Office lock file" }
        if ["crdownload", "part", "partial", "download", "opdownload"].contains(ext) { return "Unfinished download" }
        if ["tmp", "temp"].contains(ext) { return "Temporary file" }
        if f.size == 0 { return "Empty file" }
        return nil
    }

    /// The file name without extension, lowercased and with spaces tidied.
    static func plainStem(_ name: String) -> String {
        (name as NSString).deletingPathExtension.lowercased()
            .split(whereSeparator: { $0 == " " || $0 == "_" || $0 == "-" }).joined(separator: " ")
    }

    /// The name with copy/version markers removed: "Essay (2)", "Essay copy", "Essay_v3 FINAL" → "essay".
    static func stem(_ name: String) -> String {
        var s = plainStem(name)
        let patterns = [#"\s*\(\d+\)$"#, #"\s+copy(\s+\d+)?$"#, #"\s+v\s?\d+$"#, #"\s+(final|draft|old|new|edited|updated|revised)$"#]
        var changed = true
        while changed {
            changed = false
            for p in patterns {
                if let r = s.range(of: p, options: .regularExpression) { s.removeSubrange(r); changed = true }
            }
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// SHA-256 of the contents (for very big files: the size plus the first and last 8 MB).
    static func fingerprint(_ url: URL, size: Int) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        let chunk = 1 << 20
        if size > 64 << 20 {
            hasher.update(data: Data(String(size).utf8))
            guard let head = try? h.read(upToCount: 8 << 20) else { return nil }
            hasher.update(data: head)
            try? h.seek(toOffset: UInt64(size - (8 << 20)))
            guard let tail = try? h.read(upToCount: 8 << 20) else { return nil }
            hasher.update(data: tail)
        } else {
            while let data = try? h.read(upToCount: chunk), !data.isEmpty { hasher.update(data: data) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
