import AppKit
import Foundation

struct ScopeStats {
    var files = 0
    var labelled = 0
    var needsAnalysis = 0
    var inPlace = 0
    var pinned = 0
    var skipped = 0
    var inSkippedFolders = 0
    var fromOtherFolders = 0
    var duplicates = 0
    var clutter = 0
}

@MainActor
final class SorterModel: ObservableObject {
    // MARK: Folder, index and current subfolder
    @Published private(set) var root: URL?
    @Published private(set) var files: [IndexedFile] = []
    @Published private(set) var tree: FolderNode?
    @Published private(set) var isScanning = false
    /// The subfolder being sorted (nil = the whole chosen folder).
    @Published var scope: URL? { didSet { if oldValue != scope { excluded = [] } } }

    // MARK: Options (remembered between launches)
    @Published var mode: SortMode { didSet { save(mode.rawValue, "mode"); rebuildPlan() } }
    @Published var template: FolderTemplate { didSet { save(template.rawValue, "template"); rebuildPlan() } }
    @Published var includeSubfolders: Bool { didSet { save(includeSubfolders, "includeSubfolders"); rebuildPlan() } }
    @Published var engine: AIEngine { didSet { save(engine.rawValue, "engine") } }
    @Published var ollamaModel: String { didSet { save(ollamaModel, "ollamaModel") } }
    @Published var yearMeaning: YearMeaning { didSet { save(yearMeaning.rawValue, "yearMeaning"); rebuildPlan() } }
    /// Your subjects & units. When set, the AI must choose from these.
    @Published var subjects: [CourseSubject] {
        didSet {
            if let data = try? JSONEncoder().encode(subjects) { defaults.set(data, forKey: "subjects") }
            rebuildPlan()
        }
    }
    var course: Course { Course(subjects: subjects) }
    @Published var schoolPeriods: [SchoolPeriod] {
        didSet {
            if let data = try? JSONEncoder().encode(schoolPeriods) { defaults.set(data, forKey: "schoolPeriods") }
            rebuildPlan()
        }
    }
    @Published var useLearning: Bool { didSet { save(useLearning, "useLearning") } }
    @Published var strictness: Double { didSet { save(strictness, "strictness") } }
    @Published var writeLabelsToFiles: Bool { didSet { save(writeLabelsToFiles, "writeLabelsToFiles") } }
    @Published var leaveUnknownInPlace: Bool { didSet { save(leaveUnknownInPlace, "leaveUnknownInPlace"); rebuildPlan() } }
    @Published var skipAppsAndInstallers: Bool { didSet { save(skipAppsAndInstallers, "skipApps"); rebuildPlan() } }
    @Published var ignoredExtensions: String { didSet { save(ignoredExtensions, "ignoredExtensions"); rebuildPlan() } }
    @Published var removeEmptyFolders: Bool { didSet { save(removeEmptyFolders, "removeEmptyFolders") } }
    /// Folders (full paths) you chose to skip, and folder names to always skip.
    @Published var skippedFolders: [String] { didSet { save(skippedFolders, "skippedFolders"); rebuildPlan() } }
    @Published var skippedFolderNames: String { didSet { save(skippedFolderNames, "skippedFolderNames"); rebuildPlan() } }
    var skipper: FolderSkipper { FolderSkipper(paths: skippedFolders, names: skippedFolderNames) }

    // MARK: Plan for the current subfolder
    /// Put extra identical copies in a "Duplicates" folder when sorting.
    @Published var setAsideDuplicates: Bool { didSet { save(setAsideDuplicates, "setAsideDuplicates"); rebuildPlan() } }
    /// Duplicates and clutter across everything scanned (see `duplicatesInScope`).
    @Published private(set) var duplicates = DuplicateReport()
    @Published private(set) var isFindingDuplicates = false
    private let hashCache = DuplicateFinder.HashCache()
    private var duplicatesTask: Task<Void, Never>?
    private var datesTask: Task<Void, Never>?
    /// Set by "Re-sort from scratch": the next analysis ignores what was learned before,
    /// and the next sort tidies away the old, emptied folders.
    @Published private(set) var freshStart = false
    private var ignoreLearningOnce = false

    @Published private(set) var plan: [PlannedMove] = []
    @Published private(set) var stats = ScopeStats()
    @Published var excluded: Set<String> = [] { didSet { rebuildPlan() } }

    // MARK: Analysis progress
    @Published private(set) var isAnalyzing = false
    @Published private(set) var analyzed = 0
    @Published private(set) var toAnalyze = 0
    @Published private(set) var currentFile = ""
    private var analyzeTask: Task<Void, Never>?

    // MARK: Sorting
    @Published private(set) var lastMoves: [CompletedMove] = []
    @Published private(set) var justSorted: Int?
    @Published private(set) var isWorking = false
    @Published var message: String?

    // MARK: Learning
    /// Shared by every window, so they all learn from each other.
    let memory = LearnedMemory.shared

    /// The first window remembers its folder between launches; extra windows start fresh.
    let isPrimary: Bool
    let id = UUID()
    private static var primaryClaimed = false
    static func claimPrimary() -> Bool {
        defer { primaryClaimed = true }
        return !primaryClaimed
    }

    // MARK: Combine folders: other folders whose files get sorted into this one
    @Published private(set) var combineSources: [URL] = []
    private let combineKey = "combineSourceBookmarks"
    @Published private(set) var memoryCount = 0

    private let defaults = UserDefaults.standard
    private let bookmarkKey = "savedFolderBookmark"

    init(primary: Bool = true) {
        isPrimary = primary
        let d = UserDefaults.standard
        mode = SortMode(rawValue: d.string(forKey: "mode") ?? "") ?? .subject
        template = FolderTemplate(rawValue: d.string(forKey: "template") ?? "") ?? .subjectUnitYear
        includeSubfolders = d.object(forKey: "includeSubfolders") as? Bool ?? false
        engine = AIEngine(rawValue: d.string(forKey: "engine") ?? "") ?? .apple
        ollamaModel = d.string(forKey: "ollamaModel") ?? Self.recommendedOllamaModel
        yearMeaning = YearMeaning(rawValue: d.string(forKey: "yearMeaning") ?? "") ?? .schoolPeriods
        // First launch: start with your HSC subjects and modules (editable in Subjects & Units).
        var loaded = d.data(forKey: "subjects")
            .flatMap { try? JSONDecoder().decode([CourseSubject].self, from: $0) } ?? HSC.mySubjects
        if d.integer(forKey: "hscTopicsVersion") < HSC.topicsVersion {
            // Add improved built-in topic words to your saved subjects (nothing of yours is removed).
            loaded = HSC.mergeImprovedTopics(into: loaded)
            if let data = try? JSONEncoder().encode(loaded) { d.set(data, forKey: "subjects") }
            d.set(HSC.topicsVersion, forKey: "hscTopicsVersion")
        }
        subjects = loaded
        schoolPeriods = d.data(forKey: "schoolPeriods")
            .flatMap { try? JSONDecoder().decode([SchoolPeriod].self, from: $0) } ?? SchoolYears.defaultPeriods
        useLearning = d.object(forKey: "useLearning") as? Bool ?? true
        strictness = d.object(forKey: "strictness") as? Double ?? 0.88
        writeLabelsToFiles = d.object(forKey: "writeLabelsToFiles") as? Bool ?? true
        leaveUnknownInPlace = d.object(forKey: "leaveUnknownInPlace") as? Bool ?? false
        skipAppsAndInstallers = d.object(forKey: "skipApps") as? Bool ?? true
        ignoredExtensions = d.string(forKey: "ignoredExtensions") ?? ""
        removeEmptyFolders = d.object(forKey: "removeEmptyFolders") as? Bool ?? true
        setAsideDuplicates = d.object(forKey: "setAsideDuplicates") as? Bool ?? true
        skippedFolders = d.stringArray(forKey: "skippedFolders") ?? []
        skippedFolderNames = d.string(forKey: "skippedFolderNames") ?? ""
        memoryCount = memory.count
        if startDemoIfRequested() {
            // automated check
        } else if isPrimary {
            restoreCombineSources()
            restoreFolder()
        }
    }

    // MARK: Demo mode (only used by the automated screenshot check: --demo-folder <path>)

    private var pendingScopePath: String?
    private var rescanQueued = false
    private var demoAnalyzePending = false
    let demoArgs = ProcessInfo.processInfo.arguments

    func demoValue(_ flag: String) -> String? {
        guard let i = demoArgs.firstIndex(of: flag), i + 1 < demoArgs.count else { return nil }
        return demoArgs[i + 1]
    }

    private func startDemoIfRequested() -> Bool {
        // The second window in a two-window check uses its own folder.
        let twoWindows = demoArgs.contains("--demo-two-windows")
        guard isPrimary || twoWindows,
              let path = isPrimary ? demoValue("--demo-folder") : (demoValue("--demo-folder2") ?? demoValue("--demo-folder"))
        else { return false }
        demoAnalyzePending = demoArgs.contains("--demo-analyze")
        let url = URL(fileURLWithPath: path, isDirectory: true)
        includeSubfolders = demoArgs.contains("--demo-subfolders")
        if demoArgs.contains("--demo-course") {
            subjects = [
                CourseSubject(name: "English", units: (1...4).map { CourseUnit(name: "Unit \($0)") }),
                CourseSubject(name: "Engineering", units: [
                    CourseUnit(name: "Unit 3 - Digital Systems", topics: "binary, logic gates, circuits"),
                    CourseUnit(name: "Unit 4 - Mechanical", topics: "gears, forces")]),
            ]
        }
        if demoArgs.contains("--demo-hsc") { subjects = HSC.mySubjects }
        if let skip = demoValue("--demo-skip") { skippedFolders = [url.appendingPathComponent(skip).path] } else { skippedFolders = [] }
        if let scope = demoValue("--demo-scope") { pendingScopePath = url.appendingPathComponent(scope).path }
        root = url
        rescan()
        // Log window state for the automated screenshot check.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) {
            let info = NSApp.windows.map {
                "\($0.className) frame=\(NSStringFromRect($0.frame)) visible=\($0.isVisible) onScreen=\($0.isOnActiveSpace) min=\($0.isMiniaturized) level=\($0.level.rawValue) screen=\($0.screen.map { NSStringFromRect($0.frame) } ?? "none")"
            }
            FileHandle.standardError.write(("windows: \(NSApp.windows.count) active=\(NSApp.isActive) hidden=\(NSApp.isHidden)\n" + info.joined(separator: "\n") + "\n").data(using: .utf8)!)
        }
        return true
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    /// Bigger local models are much better at telling subjects apart; pick the biggest that fits in memory.
    static var memoryGB: Int { Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) }
    static var recommendedOllamaModel: String {
        memoryGB >= 24 ? "qwen2.5:14b" : memoryGB >= 12 ? "qwen2.5:7b" : "qwen2.5:3b"
    }

    var scopeURL: URL? { scope ?? root }
    var scopeName: String { scopeURL?.lastPathComponent ?? "" }
    var scopeBreadcrumb: [String] {
        guard let root, let s = scopeURL else { return [] }
        let rel = FileSorter.relativePath(of: s, to: root)
        return [root.lastPathComponent] + (rel.isEmpty ? [] : rel.split(separator: "/").map(String.init))
    }
    var includedCount: Int { plan.filter(\.included).count }

    // MARK: Folder access (user-granted, no admin needed)

    func choose(_ url: URL) {
        cancelAnalysis()
        root?.stopAccessingSecurityScopedResource()
        // Needed for folders picked in older sandboxed versions; harmless otherwise.
        _ = url.startAccessingSecurityScopedResource()
        root = url
        scope = nil
        files = []
        tree = nil
        lastMoves = []
        justSorted = nil
        saveBookmark(for: url)
        // A combine source can't be the folder itself or overlap with it.
        for source in combineSources where Self.overlaps(source, url) { removeCombineSource(source) }
        rescan()
    }

    // MARK: Combining folders

    static func overlaps(_ a: URL, _ b: URL) -> Bool {
        let p = a.standardizedFileURL.path, q = b.standardizedFileURL.path
        return p == q || p.hasPrefix(q + "/") || q.hasPrefix(p + "/")
    }

    func addCombineSources(_ urls: [URL]) {
        var refused: [String] = []
        for url in urls {
            if let root, Self.overlaps(url, root) { refused.append(url.lastPathComponent); continue }
            if combineSources.contains(where: { Self.overlaps($0, url) }) { refused.append(url.lastPathComponent); continue }
            _ = url.startAccessingSecurityScopedResource()
            combineSources.append(url)
        }
        if !refused.isEmpty {
            message = "Not added (it's already part of this window, overlaps another folder, or couldn't be opened): " + refused.joined(separator: ", ")
        }
        saveCombineSources()
        rescan()
    }

    func removeCombineSource(_ url: URL) {
        guard let i = combineSources.firstIndex(of: url) else { return }
        // Keep access while Undo might still need to move files back there.
        if !lastMoves.contains(where: { $0.from.path.hasPrefix(url.path + "/") }) {
            url.stopAccessingSecurityScopedResource()
        }
        combineSources.remove(at: i)
        saveCombineSources()
        files.removeAll { $0.url.path.hasPrefix(url.path + "/") }
        rebuildPlan()
    }

    /// The combine source a file came from, if any.
    func combineSource(of file: URL) -> URL? {
        combineSources.first { file.path.hasPrefix($0.path + "/") }
    }

    func combineSourceFileCount(_ url: URL) -> Int {
        files.filter { $0.url.path.hasPrefix(url.path + "/") }.count
    }

    private func saveCombineSources() {
        guard isPrimary else { return }
        let data = combineSources.compactMap {
            try? $0.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        }
        defaults.set(data, forKey: combineKey)
    }

    private func restoreCombineSources() {
        let saved = defaults.array(forKey: combineKey) as? [Data] ?? []
        for data in saved {
            var stale = false
            if let url = Self.resolve(data, stale: &stale) {
                _ = url.startAccessingSecurityScopedResource()
                combineSources.append(url)
            }
        }
    }

    func select(_ node: FolderNode) {
        guard !isWorking else { return }
        scope = node.id == tree?.id ? nil : node.url
        rebuildPlan()
        refreshDates()
    }

    func reveal(_ url: URL? = nil) {
        guard let target = url ?? scopeURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }

    /// Reads a saved folder reference (works for ones saved by older sandboxed versions too).
    static func resolve(_ data: Data, stale: inout Bool) -> URL? {
        if let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                              relativeTo: nil, bookmarkDataIsStale: &stale) { return url }
        return try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    private func saveBookmark(for url: URL) {
        guard isPrimary else { return }
        if let data = try? url.bookmarkData(options: .withSecurityScope,
                                             includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(data, forKey: bookmarkKey)
        }
    }

    private func restoreFolder() {
        guard let data = defaults.data(forKey: bookmarkKey) else { return }
        var stale = false
        guard let url = Self.resolve(data, stale: &stale) else { return }
        _ = url.startAccessingSecurityScopedResource()
        root = url
        if stale { saveBookmark(for: url) }
        rescan()
    }

    // MARK: Scanning (fast; reads stored labels, never calls the AI)

    func rescan() {
        guard let root else { return }
        // A scan is already running: run again when it finishes so nothing is missed.
        guard !isScanning else { rescanQueued = true; return }
        isScanning = true
        let sources = combineSources
        Task.detached(priority: .userInitiated) {
            let result = Scanner.scan(root)
            // Folders being combined in: only their files are needed, not their trees.
            let extra = sources.flatMap { Scanner.scan($0).files }
            await MainActor.run {
                self.files = result.files + extra
                self.tree = result.tree
                self.isScanning = false
                if self.rescanQueued { self.rescanQueued = false; self.rescan() }
                if self.demoAnalyzePending {
                    self.demoAnalyzePending = false
                    FileHandle.standardError.write("demo: window \(self.isPrimary ? 1 : 2) analysing \(self.filesInScope().count) files\n".data(using: .utf8)!)
                    self.analyze()
                }
                if let s = self.scope, result.tree.find(s.path) == nil { self.scope = nil }
                if let p = self.pendingScopePath, let node = result.tree.find(p) {
                    self.scope = node.url
                    self.pendingScopePath = nil
                }
                if result.truncated {
                    self.message = "This folder has more than \(Scanner.fileLimit) files, so only the first \(Scanner.fileLimit) were indexed. Choose a smaller folder for best results."
                }
                self.rebuildPlan()
                self.findDuplicates()
                self.refreshDates()
            }
        }
    }

    // MARK: Duplicates and clutter

    func findDuplicates() {
        duplicatesTask?.cancel()
        let all = files, cache = hashCache
        isFindingDuplicates = true
        duplicatesTask = Task {
            let report = await Task.detached(priority: .utility) { DuplicateFinder.find(all, cache: cache) }.value
            guard !Task.isCancelled else { return }
            duplicates = report
            isFindingDuplicates = false
            rebuildPlan()
            if demoArgs.contains("--demo-folder") {
                FileHandle.standardError.write("demo: duplicates \(report.identical.count) identical groups, \(report.versions.count) version groups, \(report.clutter.count) clutter\n".data(using: .utf8)!)
            }
        }
    }

    /// Duplicates and clutter among the files being sorted right now.
    var duplicatesInScope: DuplicateReport { duplicates.limited(to: Set(filesInScope().map(\.id))) }

    /// Moves files into a "Duplicates" folder inside the folder being sorted (Undo puts them back).
    func setAside(_ ids: [String]) {
        guard let s = scopeURL, !isWorking else { return }
        let moves = ids.compactMap { file($0) }.map {
            PlannedMove(fileID: $0.id, source: $0.url, destinationFolder: "Duplicates", info: nil, labelSource: nil,
                        confidence: nil, included: true, currentFolder: "")
        }
        guard !moves.isEmpty else { return }
        let removeEmpty = removeEmptyFolders, sources = combineSources
        isWorking = true
        Task.detached {
            let result = FileSorter.apply(moves, in: s, removeEmptyFolders: removeEmpty, sourceRoots: sources)
            await MainActor.run {
                self.lastMoves = result.moves
                self.justSorted = result.moves.count
                self.isWorking = false
                if !result.failures.isEmpty { self.message = Self.summary("Moved", result) }
                self.rescan()
            }
        }
    }

    /// Moves files to the Trash (you can put them back from the Trash in Finder).
    func moveToTrash(_ ids: [String]) {
        var done = 0, failed: [String] = []
        for f in ids.compactMap({ file($0) }) {
            do { try FileManager.default.trashItem(at: f.url, resultingItemURL: nil); done += 1 }
            catch { failed.append("\(f.name): \(error.localizedDescription)") }
        }
        message = "Moved \(done) file\(done == 1 ? "" : "s") to the Trash. To get one back, open the Trash in Finder and choose Put Back."
            + (failed.isEmpty ? "" : "\n\(failed.count) couldn't be moved:\n" + failed.prefix(5).joined(separator: "\n"))
        rescan()
    }

    // MARK: When was each file's work done?

    /// Reads the dates inside already-labelled files here that haven't had them read yet (no AI).
    func refreshDates() {
        datesTask?.cancel()
        let todo = filesInScope().filter { $0.hasCurrentLabel && ($0.meta?.dateVersion ?? 0) < WorkDate.version }
        guard !todo.isEmpty else { return }
        let periods = schoolPeriods
        datesTask = Task {
            for (n, f) in todo.enumerated() {
                if Task.isCancelled { return }
                let when = await Task.detached(priority: .utility) {
                    DocumentDates.find(url: f.url, fileName: f.name, excerpt: TextExtractor.excerpt(from: f.url, limit: 800, ocr: false),
                                       created: f.created, modified: f.modified, periods: periods)
                }.value
                // Apply to the label as it is now (it may have changed meanwhile).
                if let current = file(f.id), var meta = current.meta, current.contentKey == f.contentKey {
                    meta.apply(when)
                    store(meta, forID: f.id)
                }
                if n % 25 == 24 { rebuildPlan() }
            }
            rebuildPlan()
        }
    }

    /// The date that decides a file's school year.
    func workDate(_ file: IndexedFile) -> Date { file.meta?.workDate ?? file.schoolDate }

    // MARK: Re-sort from scratch

    /// Forgets the labels in this folder and sorts everything again as if it were new: existing
    /// folders and earlier learning aren't used, and emptied old folders are tidied away afterwards.
    func startFresh(keepMine: Bool) {
        guard !isAnalyzing, !isWorking else { return }
        for f in filesInScope() where f.meta != nil && f.meta?.pinned != true {
            if keepMine && f.meta?.source == .user { continue }
            store(nil, forID: f.id)
        }
        freshStart = true
        ignoreLearningOnce = true
        excluded = []
        rebuildPlan()
        analyze()
    }

    // MARK: Planning

    func filesInScope() -> [IndexedFile] { scopedFiles().files }

    /// Files in the selected folder (and below, if "Include subfolders" is on),
    /// minus those inside skipped folders.
    func scopedFiles() -> (files: [IndexedFile], hidden: Int) {
        guard let s = scopeURL else { return ([], 0) }
        let skipper = self.skipper
        var hidden = 0
        // The selected folder, plus every folder being combined into it.
        let bases = [s.path] + combineSources.map(\.path)
        let list = files.filter { file in
            let parent = file.url.deletingLastPathComponent().path
            guard let base = bases.first(where: { parent == $0 || parent.hasPrefix($0 + "/") }) else { return false }
            guard includeSubfolders || parent == base else { return false }
            if skipper.skips(fileIn: parent, sortingFrom: base) { hidden += 1; return false }
            return true
        }
        return (list, hidden)
    }

    // MARK: Skipping folders

    func isSkipped(_ node: FolderNode) -> Bool {
        guard let root else { return false }
        return skipper.isSkipped(node.url.path, under: root.path)
    }

    func isDirectlySkipped(_ node: FolderNode) -> Bool { skipper.isDirectlySkipped(node.url.path) }

    func toggleSkip(_ node: FolderNode) {
        let path = node.url.path
        if skippedFolders.contains(path) {
            skippedFolders.removeAll { $0 == path }
        } else if skipper.names.contains(node.name.lowercased()) {
            message = "“\(node.name)” is skipped because of its name. Remove it from “Always skip folders named” in Options."
        } else {
            skippedFolders.append(path)
        }
    }

    func pinnedInScope() -> [IndexedFile] { filesInScope().filter { $0.meta?.pinned == true } }

    /// A file needs (re-)analysis if it has no current label, or if an AI-made label
    /// doesn't fit the subjects & units you've set up. Your own labels are always kept.
    func needsAnalysis(_ file: IndexedFile) -> Bool {
        guard file.meta?.pinned != true else { return false }
        guard file.hasCurrentLabel, let meta = file.meta else { return true }
        if meta.source != .user && !course.isEmpty && !course.contains(meta.info) { return true }
        // Labels from an older, less accurate method are redone (your own labels never are).
        if (meta.source == .ai || meta.source == .topics) && !course.isEmpty && (meta.pipeline ?? 1) < CoursePipeline.version { return true }
        return false
    }

    func rebuildPlan() {
        guard let s = scopeURL else { plan = []; stats = ScopeStats(); return }
        let ignored = Set(ignoredExtensions.lowercased()
            .split { $0 == "," || $0 == " " }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) })
        let appTypes: Set<String> = ["app", "dmg", "pkg", "mpkg"]

        var st = ScopeStats()
        var result: [PlannedMove] = []
        let scoped = scopedFiles()
        st.inSkippedFolders = scoped.hidden
        let inScope = duplicates.limited(to: Set(scoped.files.map(\.id)))
        let extraCopies = inScope.extraCopies
        st.duplicates = inScope.groups.reduce(0) { $0 + $1.extras.count }
        st.clutter = inScope.clutter.count
        for file in scoped.files {
            st.files += 1
            if file.meta?.pinned == true { st.pinned += 1; continue }
            if setAsideDuplicates && extraCopies.contains(file.id) {
                // An identical copy of another file: goes to "Duplicates" instead of a subject folder.
                let parent = file.url.deletingLastPathComponent()
                let otherSource = combineSource(of: file.url)
                let current = otherSource.map { $0.lastPathComponent + "/" + FileSorter.relativePath(of: parent, to: $0) }
                    ?? FileSorter.relativePath(of: parent, to: s)
                if otherSource == nil && current.lowercased() == "duplicates" { st.inPlace += 1; continue }
                result.append(PlannedMove(fileID: file.id, source: file.url, destinationFolder: "Duplicates", info: nil,
                                          labelSource: nil, confidence: nil, included: !excluded.contains(file.id),
                                          currentFolder: current, fromOtherFolder: otherSource != nil))
                continue
            }
            let stale = needsAnalysis(file)
            if !stale { st.labelled += 1 }
            let ext = file.url.pathExtension.lowercased()
            if ignored.contains(ext) || (skipAppsAndInstallers && appTypes.contains(ext)) { st.skipped += 1; continue }

            var info: SubjectInfo?
            let dest: String
            if mode == .subject {
                guard !stale, let label = effectiveInfo(file) else { st.needsAnalysis += 1; continue }
                if leaveUnknownInPlace && label.isUnsorted { st.skipped += 1; continue }
                info = label
                dest = label.path(template)
            } else {
                dest = FileSorter.folder(for: file, mode: mode)
            }
            let parent = file.url.deletingLastPathComponent()
            let otherSource = combineSource(of: file.url)
            let current: String
            if let otherSource {
                // Show where it's coming from, e.g. "Desktop › Notes".
                let rel = FileSorter.relativePath(of: parent, to: otherSource)
                current = otherSource.lastPathComponent + (rel.isEmpty ? "" : "/" + rel)
                st.fromOtherFolders += 1
            } else {
                current = FileSorter.relativePath(of: parent, to: s)
                if current.lowercased() == dest.lowercased() { st.inPlace += 1; continue }
            }

            result.append(PlannedMove(fileID: file.id, source: file.url, destinationFolder: dest, info: info,
                                      labelSource: mode == .subject ? file.meta?.source : nil,
                                      confidence: file.meta?.confidence,
                                      included: !excluded.contains(file.id), currentFolder: current,
                                      fromOtherFolder: otherSource != nil))
        }
        plan = result.sorted {
            ($0.destinationFolder, $0.fileName.lowercased()) < ($1.destinationFolder, $1.fileName.lowercased())
        }
        stats = st
    }

    /// The label to sort by. With school years by date, the year comes from the file's date
    /// (so editing the date ranges re-sorts instantly), unless you typed the year yourself.
    func effectiveInfo(_ file: IndexedFile) -> SubjectInfo? {
        guard file.hasCurrentLabel, let meta = file.meta else { return nil }
        var info = meta.info
        if yearMeaning == .schoolPeriods && meta.yearByUser != true {
            if let written = meta.writtenYear, schoolPeriods.contains(where: { $0.name == written }) {
                info.year = FileSorter.folderName(written, fallback: "School Year")
            } else {
                info.year = SchoolYears.name(for: workDate(file), in: schoolPeriods)
            }
        }
        return info
    }

    func addSchoolPeriod() {
        let cal = Calendar.current
        let earliest = schoolPeriods.map(\.start).min() ?? Date()
        let end = cal.date(byAdding: .day, value: -1, to: earliest) ?? earliest
        let start = cal.date(byAdding: .year, value: -1, to: cal.date(byAdding: .day, value: 1, to: end) ?? end) ?? end
        schoolPeriods.append(SchoolPeriod(name: "Previous Year", start: start, end: end))
    }

    func setIncluded(_ ids: [String], _ included: Bool) {
        var set = excluded
        for id in ids { if included { set.remove(id) } else { set.insert(id) } }
        excluded = set
    }

    // MARK: AI analysis — results are saved per file as they arrive, so
    // stopping, switching subfolders or quitting never loses work.

    /// Analyses files in the current subfolder that have no up-to-date label,
    /// or exactly `ids` if given (used for "Analyze Again").
    func analyze(only ids: [String]? = nil) {
        guard !isAnalyzing, !isWorking else { return }
        let targets: [IndexedFile]
        if let ids {
            let wanted = Set(ids)
            targets = files.filter { wanted.contains($0.id) && $0.meta?.pinned != true }
        } else {
            // Identical extra copies go to "Duplicates" anyway, so they don't need the AI.
            let skip = setAsideDuplicates ? duplicates.extraCopies : []
            targets = filesInScope().filter { needsAnalysis($0) && !skip.contains($0.id) }
        }
        guard !targets.isEmpty else { return }

        analyzed = 0
        toAnalyze = targets.count
        isAnalyzing = true
        let yearMeaning = self.yearMeaning, engine = self.engine, ollamaModel = self.ollamaModel
        let useLearning = self.useLearning && !ignoreLearningOnce, strictness = self.strictness
        ignoreLearningOnce = false
        let periods = self.schoolPeriods
        let course = self.course
        let choices = course.choices

        analyzeTask = Task {
            var vocab = Vocabulary(labels: memory.labels + files.compactMap { $0.hasCurrentLabel ? $0.meta?.info : nil })
            var classifier: (any SubjectClassifier)?
            var aiError: String?
            var failures = 0, waitingForAI = 0

            fileLoop: for (n, file) in targets.enumerated() {
                if Task.isCancelled { break }
                currentFile = file.name
                let (excerpt, vector, when) = await Task.detached(priority: .userInitiated) { () -> (String, [Float]?, WorkDate) in
                    let text = TextExtractor.excerpt(from: file.url)
                    let when = DocumentDates.find(url: file.url, fileName: file.name, excerpt: text,
                                                  created: file.created, modified: file.modified, periods: periods)
                    return (text, Embedder.vector(fileName: file.name, excerpt: text), when)
                }.value
                if Task.isCancelled { break }

                var label: SubjectInfo?
                var source = LabelSource.ai
                var confidence: Double?

                // 1. Instant: reuse the label of very similar files you've already sorted.
                if useLearning, let vector,
                   let guess = memory.guess(for: vector, threshold: strictness, yearMeaning: yearMeaning),
                   course.isEmpty || course.contains(guess.info) {
                    label = guess.info
                    source = .similar
                    confidence = guess.confidence
                }

                // 2. With subjects & units set up: topic words first, then two small AI questions.
                if label == nil && !choices.isEmpty {
                    if classifier == nil && aiError == nil {
                        do {
                            let c = try Classifiers.make(engine, ollamaModel: ollamaModel)
                            try await c.checkAvailability()
                            classifier = c
                        } catch {
                            aiError = error.localizedDescription
                        }
                    }
                    let hints = (useLearning ? vector : nil).map {
                        memory.neighbors(of: $0, k: 3).filter {
                            $0.similarity > 0.72 && course.contains(
                                SubjectInfo(subject: $0.example.subject, unit: $0.example.unit, year: ""))
                        }
                    } ?? []
                    do {
                        if let result = try await CoursePipeline.classify(
                            fileName: file.name, excerpt: excerpt, course: course,
                            similar: hints.map { "\($0.example.fileName) → \($0.example.subject) › \($0.example.unit)" },
                            yearMeaning: yearMeaning, classifier: classifier) {
                            label = result.info
                            source = result.source
                            confidence = result.confidence
                        } else {
                            waitingForAI += 1
                            continue fileLoop
                        }
                    } catch {
                        if Task.isCancelled { break fileLoop }
                        failures += 1
                        label = SubjectInfo(subject: "Unsorted", unit: "", year: "")
                    }
                }

                // 3. No subjects set up: the AI names the subject and unit itself.
                if label == nil {
                    if classifier == nil && aiError == nil {
                        do {
                            let c = try Classifiers.make(engine, ollamaModel: ollamaModel)
                            try await c.checkAvailability()
                            classifier = c
                        } catch {
                            aiError = error.localizedDescription
                        }
                    }
                    guard let classifier else { waitingForAI += 1; continue fileLoop }
                    // Only near-matches help; measured: different subjects can still score ~0.6.
                    let hints = (useLearning ? vector : nil).map {
                        memory.neighbors(of: $0, k: 3).filter {
                            $0.similarity > 0.72 && (course.isEmpty || course.contains(
                                SubjectInfo(subject: $0.example.subject, unit: $0.example.unit, year: "")))
                        }
                    } ?? []
                    let input = ClassifierInput(
                        fileName: file.name, excerpt: excerpt,
                        knownSubjects: vocab.subjects, knownUnits: vocab.units,
                        similar: hints.map { "\($0.example.fileName) → \($0.example.subject) › \($0.example.unit)" },
                        yearMeaning: yearMeaning)
                    do {
                        if choices.isEmpty {
                            label = try await classifier.classify(input)
                        } else {
                            // Must pick one of your subjects & units.
                            let answer = try await classifier.choose(input, options: choices.map(\.label),
                                                                     descriptions: choices.map(\.description))
                            var info = course.info(forChoice: answer.choice)
                            info.year = answer.year
                            label = info
                        }
                    } catch {
                        if Task.isCancelled { break fileLoop }
                        failures += 1
                        label = SubjectInfo(subject: "Unsorted", unit: "", year: "")
                    }
                }

                guard var info = label else { continue }
                if choices.isEmpty { info = vocab.normalize(info) }
                info.year = fillYear(info.year, file: file, excerpt: excerpt, meaning: yearMeaning, when: when)
                vocab.learn(info)
                var meta = FileMeta(subject: info.subject, unit: info.unit, year: info.year, source: source,
                                    confidence: confidence, vector: vector.map(VectorCodec.encode),
                                    contentKey: file.contentKey, pinned: file.meta?.pinned ?? false)
                meta.pipeline = CoursePipeline.version
                meta.apply(when)
                store(meta, forID: file.id)
                analyzed = n + 1
                if n % 4 == 3 { rebuildPlan() }
            }

            isAnalyzing = false
            currentFile = ""
            analyzeTask = nil
            rebuildPlan()
            if demoArgs.contains("--demo-folder") {
                FileHandle.standardError.write("demo: window \(isPrimary ? 1 : 2) finished analysing, \(stats.labelled) labelled\n".data(using: .utf8)!)
            }

            var notes: [String] = []
            if let aiError, waitingForAI > 0 {
                notes.append("\(waitingForAI) file\(waitingForAI == 1 ? "" : "s") still need the AI: \(aiError)")
            }
            if failures > 0 {
                notes.append("\(failures) file\(failures == 1 ? "" : "s") couldn't be analysed and went to Unsorted. You can edit them before sorting.")
            }
            if !notes.isEmpty { message = notes.joined(separator: "\n\n") }
        }
    }

    func cancelAnalysis() {
        analyzeTask?.cancel()
    }

    private func fillYear(_ year: String, file: IndexedFile, excerpt: String, meaning: YearMeaning, when: WorkDate) -> String {
        let cleaned = FileSorter.folderName(year, fallback: "")
        if !cleaned.isEmpty && cleaned != "Unknown Year" { return cleaned }
        if let hint = YearHint.find(in: file.name, meaning: meaning) ?? YearHint.find(in: excerpt, meaning: meaning) {
            return hint
        }
        switch meaning {
        case .calendar: return String(Calendar.current.component(.year, from: when.date ?? file.modified))
        case .gradeLevel: return "Unknown Year"
        case .schoolPeriods:
            if let written = when.writtenYear { return FileSorter.folderName(written, fallback: "School Year") }
            return SchoolYears.name(for: when.date ?? file.schoolDate, in: schoolPeriods)
        }
    }

    private func store(_ meta: FileMeta?, forID id: String) {
        guard let i = files.firstIndex(where: { $0.id == id }) else { return }
        files[i].meta = meta
        if let meta {
            if writeLabelsToFiles { MetaStore.write(meta, to: files[i].url) }
        } else {
            MetaStore.remove(from: files[i].url)
        }
    }

    func file(_ id: String) -> IndexedFile? { files.first { $0.id == id } }

    // MARK: Editing labels (your edits always win and are learned from)

    /// Sets any non-nil, non-empty field on every file in `ids`. Empty fields are left as they were.
    func edit(_ ids: [String], subject: String? = nil, unit: String? = nil, year: String? = nil, pinned: Bool? = nil) {
        func clean(_ s: String?) -> String? {
            guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            return t
        }
        let newSubject = clean(subject), newUnit = clean(unit), newYear = clean(year)
        let labelChanged = newSubject != nil || newUnit != nil || newYear != nil
        var needVectors: [IndexedFile] = []

        for id in ids {
            guard let file = self.file(id) else { continue }
            var meta = file.meta ?? FileMeta(subject: "", unit: "", year: "", source: .ai, confidence: nil,
                                             vector: nil, contentKey: "", pinned: false)
            if labelChanged {
                if !file.hasCurrentLabel { meta.subject = ""; meta.unit = ""; meta.year = "" }
                if let newSubject { meta.subject = newSubject }
                if let newUnit { meta.unit = newUnit }
                if let newYear { meta.year = newYear; meta.yearByUser = true }
                meta.source = .user
                meta.confidence = nil
                meta.contentKey = file.contentKey
                meta.labeledAt = Date()
                if let v = meta.vector { memory.add(vector: v, info: meta.info, fileName: file.name) } else { needVectors.append(file) }
            }
            if let pinned { meta.pinned = pinned }
            store(meta, forID: id)
        }
        memory.save()
        memoryCount = memory.count
        rebuildPlan()

        // Files you labelled by hand before they were analysed: compute their vector so they can teach the AI.
        guard !needVectors.isEmpty else { return }
        Task {
            for file in needVectors {
                let v = await Task.detached { () -> [Float]? in
                    Embedder.vector(fileName: file.name, excerpt: TextExtractor.excerpt(from: file.url))
                }.value
                guard let v, var meta = self.file(file.id)?.meta else { continue }
                meta.vector = VectorCodec.encode(v)
                store(meta, forID: file.id)
                memory.add(vector: meta.vector!, info: meta.info, fileName: file.name)
            }
            memory.save()
            memoryCount = memory.count
        }
    }

    /// Removes AI-made labels in the current subfolder (your own labels are kept).
    func clearAILabels() {
        for file in filesInScope() where file.meta != nil && file.meta?.source != .user {
            if file.meta?.pinned == true {
                var meta = file.meta!
                meta.subject = ""; meta.unit = ""; meta.year = ""; meta.vector = nil; meta.contentKey = ""
                store(meta, forID: file.id)
            } else {
                store(nil, forID: file.id)
            }
        }
        rebuildPlan()
    }

    func reanalyzeScope() {
        analyze(only: filesInScope().filter { $0.meta?.source != .user }.map(\.id))
    }

    /// Adds any of your HSC subjects that aren't in the list yet (keeps your edits).
    func addMissingHSCSubjects() {
        let existing = Set(subjects.map { $0.name.lowercased() })
        subjects += HSC.mySubjects.filter { !existing.contains($0.name.lowercased()) }
    }

    /// Replaces the whole list with the built-in HSC subjects and modules.
    func resetToHSCSubjects() {
        subjects = HSC.mySubjects
    }

    /// Fills subjects & units from folders that already exist (e.g. English/Unit 1 …).
    func importCourseFromFolders() {
        guard let node = scopeURL.flatMap({ tree?.find($0.path) }) ?? tree else { return }
        let found = Course.fromFolders(node)
        guard !found.isEmpty else {
            message = "No Subject/Unit folders found in “\(node.name)”. Add your subjects by hand instead."
            return
        }
        let existing = Set(subjects.map { $0.name.lowercased() })
        subjects += found.filter { !existing.contains($0.name.lowercased()) }
    }

    func forgetLearning() {
        memory.forget()
        memoryCount = 0
    }

    // MARK: Sorting

    func sort() {
        guard let s = scopeURL, !isAnalyzing, !isWorking else { return }
        let moves = plan.filter(\.included)
        guard !moves.isEmpty else { return }

        // Sorting means you accepted these labels, so remember them for next time.
        if mode == .subject {
            for move in moves {
                if let meta = file(move.fileID)?.meta, let v = meta.vector {
                    memory.add(vector: v, info: meta.info, fileName: move.fileName)
                }
            }
            memory.save()
            memoryCount = memory.count
        }

        // After "Re-sort from scratch", the old folders are always tidied away once emptied.
        let removeEmpty = removeEmptyFolders || freshStart
        freshStart = false
        let sources = combineSources
        isWorking = true
        Task.detached {
            let result = FileSorter.apply(moves, in: s, removeEmptyFolders: removeEmpty, sourceRoots: sources)
            await MainActor.run {
                self.lastMoves = result.moves
                self.justSorted = result.moves.count
                self.isWorking = false
                self.excluded = []
                if !result.failures.isEmpty { self.message = Self.summary("Sorted", result) }
                self.rescan()
            }
        }
    }

    func undo() {
        guard !lastMoves.isEmpty, !isWorking else { return }
        let moves = lastMoves
        isWorking = true
        Task.detached {
            let result = FileSorter.undo(moves)
            await MainActor.run {
                self.lastMoves = []
                self.justSorted = nil
                self.isWorking = false
                self.message = Self.summary("Restored", result)
                self.rescan()
            }
        }
    }

    /// Leaves the "done" screen (Undo is no longer offered after this).
    func finish() {
        justSorted = nil
        lastMoves = []
    }

    private nonisolated static func summary(_ verb: String, _ r: SortResult) -> String {
        var text = "\(verb) \(r.moves.count) file\(r.moves.count == 1 ? "" : "s")."
        if !r.failures.isEmpty {
            text += "\n\(r.failures.count) failed:\n" + r.failures.prefix(5).joined(separator: "\n")
        }
        return text
    }
}
