import Foundation

/// One file found while scanning, plus the label stored on it (if any).
struct IndexedFile: Identifiable, Hashable {
    let url: URL
    let size: Int
    let modified: Date
    var meta: FileMeta?

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var contentKey: String { FileMeta.contentKey(size: size, modified: modified) }

    /// True if the stored label still applies (labels you set are always kept;
    /// AI labels are redone if the file's contents changed).
    var hasCurrentLabel: Bool {
        guard let meta, !meta.subject.isEmpty || meta.source == .user else { return false }
        return meta.source == .user || meta.contentKey == contentKey
    }
}

struct FolderNode: Identifiable, Hashable {
    let url: URL
    var children: [FolderNode]
    /// Files in this folder and everything below it.
    var fileCount: Int

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var childNodes: [FolderNode]? { children.isEmpty ? nil : children }

    func find(_ path: String) -> FolderNode? {
        if id == path { return self }
        for child in children where path == child.id || path.hasPrefix(child.id + "/") {
            if let hit = child.find(path) { return hit }
        }
        return nil
    }
}

struct ScanResult {
    let files: [IndexedFile]
    let tree: FolderNode
    let truncated: Bool
}

/// Walks the whole chosen folder once. Reading the stored labels is fast,
/// so rescans are cheap and never need the AI.
enum Scanner {
    static let fileLimit = 50_000

    static func scan(_ root: URL) -> ScanResult {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey]
        var files: [IndexedFile] = []
        var dirs: [URL] = []
        var truncated = false

        if let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                       options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in walker {
                let values = try? url.resourceValues(forKeys: Set(keys))
                if values?.isDirectory == true && values?.isPackage != true {
                    dirs.append(url)
                    continue
                }
                if url.pathExtension.lowercased() == "icloud" { continue } // not-downloaded iCloud stubs
                if files.count >= fileLimit { truncated = true; break }
                files.append(IndexedFile(url: url,
                                         size: values?.fileSize ?? 0,
                                         modified: values?.contentModificationDate ?? .distantPast,
                                         meta: MetaStore.read(url)))
            }
        }
        return ScanResult(files: files, tree: buildTree(root: root, dirs: dirs, files: files), truncated: truncated)
    }

    private static func buildTree(root: URL, dirs: [URL], files: [IndexedFile]) -> FolderNode {
        var childDirs: [String: [URL]] = [:]
        for dir in dirs { childDirs[dir.deletingLastPathComponent().path, default: []].append(dir) }
        var direct: [String: Int] = [:]
        for file in files { direct[file.url.deletingLastPathComponent().path, default: 0] += 1 }

        func build(_ url: URL) -> FolderNode {
            let kids = (childDirs[url.path] ?? [])
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .map(build)
            let count = (direct[url.path] ?? 0) + kids.reduce(0) { $0 + $1.fileCount }
            return FolderNode(url: url, children: kids, fileCount: count)
        }
        return build(root)
    }
}
