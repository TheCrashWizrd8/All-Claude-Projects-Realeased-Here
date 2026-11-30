import Foundation

/// One file found while scanning, plus the label stored on it (if any).
struct IndexedFile: Identifiable, Hashable {
    let url: URL
    let size: Int
    let modified: Date
    let created: Date
    var meta: FileMeta?

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var contentKey: String { FileMeta.contentKey(size: size, modified: modified) }
    /// The date used for school years: the earlier of created / last changed.
    var schoolDate: Date { min(created, modified) }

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
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey,
                                      .contentModificationDateKey, .creationDateKey]
        // macOS can report the same folder as e.g. /var/… or /private/var/…; always rebuild
        // paths on top of `root` exactly as given so subfolder lookups match.
        let rootPath = root.path
        let resolvedPath = root.resolvingSymlinksInPath().path
        func normalize(_ url: URL, isDirectory: Bool) -> URL {
            for base in [rootPath, resolvedPath] where url.path.hasPrefix(base + "/") {
                return root.appendingPathComponent(String(url.path.dropFirst(base.count + 1)), isDirectory: isDirectory)
            }
            let r = url.resolvingSymlinksInPath().path
            if r.hasPrefix(resolvedPath + "/") {
                return root.appendingPathComponent(String(r.dropFirst(resolvedPath.count + 1)), isDirectory: isDirectory)
            }
            return url
        }
        var files: [IndexedFile] = []
        var dirs: [URL] = []
        var truncated = false

        if let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                       options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let found as URL in walker {
                let values = try? found.resourceValues(forKeys: Set(keys))
                if values?.isDirectory == true && values?.isPackage != true {
                    dirs.append(normalize(found, isDirectory: true))
                    continue
                }
                let url = normalize(found, isDirectory: false)
                if url.pathExtension.lowercased() == "icloud" { continue } // not-downloaded iCloud stubs
                if files.count >= fileLimit { truncated = true; break }
                files.append(IndexedFile(url: url,
                                         size: values?.fileSize ?? 0,
                                         modified: values?.contentModificationDate ?? .distantPast,
                                         created: values?.creationDate ?? values?.contentModificationDate ?? .distantPast,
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

/// Decides which folders to leave out: specific folders you picked, plus any folder with a
/// name on your "always skip" list. Only folders *below* the one you're sorting are skipped,
/// so you can still select a skipped folder and sort it on its own.
struct FolderSkipper {
    let paths: Set<String>
    let names: Set<String>

    init(paths: [String], names: String) {
        self.paths = Set(paths)
        self.names = Set(names.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty })
    }

    var isEmpty: Bool { paths.isEmpty && names.isEmpty }

    private func hit(_ dir: String) -> Bool {
        paths.contains(dir) || names.contains((dir as NSString).lastPathComponent.lowercased())
    }

    /// True if any folder between `scope` (exclusive) and the file's folder (inclusive) is skipped.
    func skips(fileIn parent: String, sortingFrom scope: String) -> Bool {
        guard !isEmpty else { return false }
        var dir = parent
        while dir.hasPrefix(scope + "/") {
            if hit(dir) { return true }
            dir = (dir as NSString).deletingLastPathComponent
        }
        return false
    }

    /// For the sidebar: is this folder, or a folder above it (below `root`), skipped?
    func isSkipped(_ folder: String, under root: String) -> Bool {
        skips(fileIn: folder, sortingFrom: root)
    }

    /// Is this exact folder on the list (by path or by name)?
    func isDirectlySkipped(_ folder: String) -> Bool { hit(folder) }
}
