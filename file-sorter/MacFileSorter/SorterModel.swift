import AppKit
import Foundation

@MainActor
final class SorterModel: ObservableObject {
    @Published private(set) var folder: URL?
    @Published var mode: SortMode = .subject { didSet { refreshPlan() } }
    @Published var plan: [PlannedMove] = []
    @Published private(set) var lastMoves: [CompletedMove] = []
    @Published private(set) var isWorking = false
    @Published var message: String?

    // AI settings (remembered between launches)
    @Published var engine: AIEngine { didSet { defaults.set(engine.rawValue, forKey: "engine") } }
    @Published var ollamaModel: String { didSet { defaults.set(ollamaModel, forKey: "ollamaModel") } }
    @Published var yearMeaning: YearMeaning { didSet { defaults.set(yearMeaning.rawValue, forKey: "yearMeaning") } }

    // AI progress
    @Published private(set) var isAnalyzing = false
    @Published private(set) var analyzed = 0
    @Published private(set) var toAnalyze = 0
    @Published private(set) var currentFile = ""
    @Published private(set) var looseFileCount = 0
    private var analyzeTask: Task<Void, Never>?

    private let defaults = UserDefaults.standard
    private let bookmarkKey = "savedFolderBookmark"

    init() {
        engine = AIEngine(rawValue: defaults.string(forKey: "engine") ?? "") ?? .apple
        ollamaModel = defaults.string(forKey: "ollamaModel") ?? "llama3.2"
        yearMeaning = YearMeaning(rawValue: defaults.string(forKey: "yearMeaning") ?? "") ?? .calendar
        restoreFolder()
    }

    var groupedPlan: [(folder: String, files: [PlannedMove])] {
        Dictionary(grouping: plan, by: \.destinationFolder)
            .map { ($0.key, $0.value.sorted { $0.fileName.lowercased() < $1.fileName.lowercased() }) }
            .sorted { $0.folder.localizedStandardCompare($1.folder) == .orderedAscending }
    }

    // MARK: Folder access (user-granted, no admin needed)

    func choose(_ url: URL) {
        folder?.stopAccessingSecurityScopedResource()
        guard url.startAccessingSecurityScopedResource() else {
            message = "Couldn't get access to that folder."
            return
        }
        folder = url
        lastMoves = []
        saveBookmark(for: url)
        refreshPlan()
    }

    func revealInFinder() {
        guard let folder else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    private func saveBookmark(for url: URL) {
        if let data = try? url.bookmarkData(options: .withSecurityScope,
                                             includingResourceValuesForKeys: nil,
                                             relativeTo: nil) {
            defaults.set(data, forKey: bookmarkKey)
        }
    }

    private func restoreFolder() {
        guard let data = defaults.data(forKey: bookmarkKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return }
        folder = url
        if stale { saveBookmark(for: url) }
        refreshPlan()
    }

    // MARK: Planning

    func refreshPlan() {
        cancelAnalysis()
        guard let folder else { plan = []; looseFileCount = 0; return }
        do {
            looseFileCount = try FileSorter.looseFiles(in: folder).count
            // Subject mode needs the AI, which is slow, so it waits for "Analyze".
            plan = mode == .subject ? [] : try FileSorter.plan(folder: folder, mode: mode)
        } catch {
            plan = []
            message = "Couldn't read folder: \(error.localizedDescription)"
        }
    }

    func updateInfo(for id: PlannedMove.ID, to info: SubjectInfo) {
        guard let i = plan.firstIndex(where: { $0.id == id }) else { return }
        plan[i].info = SubjectInfo(subject: info.subject.trimmingCharacters(in: .whitespaces),
                                   unit: info.unit.trimmingCharacters(in: .whitespaces),
                                   year: info.year.trimmingCharacters(in: .whitespaces))
    }

    // MARK: AI analysis

    func analyze() {
        guard let folder, !isAnalyzing else { return }
        let files: [LooseFile]
        let classifier: any SubjectClassifier
        do {
            files = try FileSorter.looseFiles(in: folder)
            classifier = try Classifiers.make(engine, ollamaModel: ollamaModel)
        } catch {
            message = error.localizedDescription
            return
        }
        guard !files.isEmpty else { return }

        plan = []
        analyzed = 0
        toAnalyze = files.count
        isAnalyzing = true
        let yearMeaning = self.yearMeaning

        analyzeTask = Task {
            defer { isAnalyzing = false; currentFile = "" }
            do {
                try await classifier.checkAvailability()
            } catch {
                message = error.localizedDescription
                return
            }

            var vocab = Vocabulary(existingFolders: folder)
            var failures = 0

            for file in files {
                if Task.isCancelled { break }
                currentFile = file.url.lastPathComponent
                let excerpt = await Task.detached(priority: .userInitiated) {
                    TextExtractor.excerpt(from: file.url)
                }.value

                let input = ClassifierInput(fileName: file.url.lastPathComponent, excerpt: excerpt,
                                            knownSubjects: vocab.subjects, knownUnits: vocab.units,
                                            yearMeaning: yearMeaning)
                var info: SubjectInfo
                do {
                    info = try await classifier.classify(input)
                } catch {
                    if Task.isCancelled { break }
                    failures += 1
                    info = SubjectInfo(subject: "Unsorted", unit: "", year: "")
                }
                info = vocab.normalize(info)
                info.year = Self.fillYear(info.year, modified: file.modified, meaning: yearMeaning)
                vocab.learn(info)

                plan.append(PlannedMove(source: file.url, info: info))
                analyzed += 1
            }
            if failures > 0 {
                message = "\(failures) file\(failures == 1 ? "" : "s") couldn't be analysed and went to Unsorted. You can edit them before sorting."
            }
        }
    }

    /// Leaves the "done" screen (Undo is no longer offered after this).
    func finish() {
        lastMoves = []
        refreshPlan()
    }

    func cancelAnalysis() {
        analyzeTask?.cancel()
        analyzeTask = nil
    }

    private static func fillYear(_ year: String, modified: Date, meaning: YearMeaning) -> String {
        let cleaned = FileSorter.folderName(year, fallback: "")
        if !cleaned.isEmpty { return cleaned }
        switch meaning {
        case .calendar: return String(Calendar.current.component(.year, from: modified))
        case .gradeLevel: return "Unknown Year"
        }
    }

    // MARK: Sorting

    func sort() {
        guard let folder, !plan.isEmpty, !isAnalyzing else { return }
        let plan = self.plan
        isWorking = true
        Task.detached {
            let result = FileSorter.apply(plan, in: folder)
            await MainActor.run {
                self.lastMoves = result.moves
                self.isWorking = false
                self.message = Self.summary("Sorted", result)
                self.refreshPlan()
            }
        }
    }

    func undo() {
        guard !lastMoves.isEmpty else { return }
        let moves = lastMoves
        isWorking = true
        Task.detached {
            let result = FileSorter.undo(moves)
            await MainActor.run {
                self.lastMoves = []
                self.isWorking = false
                self.message = Self.summary("Restored", result)
                self.refreshPlan()
            }
        }
    }

    private nonisolated static func summary(_ verb: String, _ r: SortResult) -> String {
        var text = "\(verb) \(r.moves.count) file\(r.moves.count == 1 ? "" : "s")."
        if !r.failures.isEmpty {
            text += "\n\(r.failures.count) failed:\n" + r.failures.prefix(5).joined(separator: "\n")
        }
        return text
    }
}

/// Keeps names consistent: "maths", "Math" and "Mathematics" shouldn't become three folders.
/// Seeds itself from folders that already exist (e.g. from an earlier sort).
struct Vocabulary {
    private(set) var subjects: [String] = []
    private(set) var units: [String: [String]] = [:]

    private static let aliases: [String: String] = [
        "math": "Mathematics", "maths": "Mathematics",
        "bio": "Biology", "chem": "Chemistry", "phys": "Physics",
        "cs": "Computer Science", "comp sci": "Computer Science", "computing": "Computer Science",
        "pe": "Physical Education", "econ": "Economics", "geo": "Geography",
        "english language": "English", "english literature": "English",
    ]

    init(existingFolders root: URL) {
        for subject in FileSorter.subfolderNames(of: root) {
            subjects.append(subject)
            units[subject] = FileSorter.subfolderNames(of: root.appendingPathComponent(subject))
        }
    }

    func normalize(_ info: SubjectInfo) -> SubjectInfo {
        var subject = FileSorter.folderName(info.subject, fallback: "Unsorted")
        subject = Self.aliases[subject.lowercased()] ?? subject
        subject = match(subject, in: subjects)
        let unit = match(FileSorter.folderName(info.unit, fallback: "General"), in: units[subject] ?? [])
        return SubjectInfo(subject: subject, unit: unit, year: info.year)
    }

    mutating func learn(_ info: SubjectInfo) {
        if !subjects.contains(info.subject) { subjects.append(info.subject) }
        if !(units[info.subject] ?? []).contains(info.unit) { units[info.subject, default: []].append(info.unit) }
    }

    /// Reuses an existing spelling if it matches ignoring case and punctuation.
    private func match(_ name: String, in known: [String]) -> String {
        let key = Self.key(name)
        return known.first { Self.key($0) == key } ?? name
    }

    private static func key(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
