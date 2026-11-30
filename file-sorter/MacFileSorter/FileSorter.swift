import Foundation
import UniformTypeIdentifiers

enum SortMode: String, CaseIterable, Identifiable {
    case subject = "Smart Sort"
    case type = "By Type"
    case month = "By Month"
    case fileExtension = "By Extension"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .subject: return "sparkles"
        case .type: return "square.grid.2x2"
        case .month: return "calendar"
        case .fileExtension: return "doc.text.magnifyingglass"
        }
    }
}

enum LabelPart { case subject, unit, year }

/// How the AI's labels turn into nested folders.
enum FolderTemplate: String, CaseIterable, Identifiable {
    case subjectUnitYear = "Subject › Unit › Year"
    case subjectYearUnit = "Subject › Year › Unit"
    case yearSubjectUnit = "Year › Subject › Unit"
    case subjectUnit = "Subject › Unit"
    case subjectYear = "Subject › Year"
    case yearSubject = "Year › Subject"
    case subjectOnly = "Subject only"
    var id: String { rawValue }

    var parts: [LabelPart] {
        switch self {
        case .subjectUnitYear: return [.subject, .unit, .year]
        case .subjectYearUnit: return [.subject, .year, .unit]
        case .yearSubjectUnit: return [.year, .subject, .unit]
        case .subjectUnit: return [.subject, .unit]
        case .subjectYear: return [.subject, .year]
        case .yearSubject: return [.year, .subject]
        case .subjectOnly: return [.subject]
        }
    }
}

/// Subject / unit / year chosen for one file (by the AI, learned, or set by you).
struct SubjectInfo: Codable, Hashable {
    var subject: String
    var unit: String
    var year: String

    var subjectFolder: String { FileSorter.folderName(subject, fallback: "Unsorted") }
    var unitFolder: String { FileSorter.folderName(unit, fallback: "General") }
    var yearFolder: String { FileSorter.folderName(year, fallback: "Unknown Year") }
    var isUnsorted: Bool { subjectFolder == "Unsorted" }

    func path(_ template: FolderTemplate) -> String {
        template.parts.map { part -> String in
            switch part {
            case .subject: return subjectFolder
            case .unit: return unitFolder
            case .year: return yearFolder
            }
        }
        .joined(separator: "/")
    }
}

struct PlannedMove: Identifiable, Hashable {
    let fileID: String
    let source: URL
    var destinationFolder: String
    var info: SubjectInfo?
    var labelSource: LabelSource?
    var confidence: Double?
    var included: Bool
    /// Where the file is now, relative to the folder being sorted ("" = top level),
    /// or "OtherFolder/…" for files being combined in from another folder.
    var currentFolder: String
    /// True if the file comes from another folder being combined into this one.
    var fromOtherFolder: Bool = false

    var id: String { fileID }
    var fileName: String { source.lastPathComponent }
}

struct CompletedMove: Hashable {
    let from: URL
    let to: URL
    let root: URL
}

struct SortResult {
    var moves: [CompletedMove] = []
    var failures: [String] = []
}

enum FileSorter {
    private static let fm = FileManager.default

    // MARK: Destinations for the non-AI modes

    static func folder(for file: IndexedFile, mode: SortMode) -> String {
        switch mode {
        case .subject, .type:
            return category(for: file.url)
        case .month:
            return monthFormatter.string(from: file.modified)
        case .fileExtension:
            let ext = file.url.pathExtension.uppercased()
            return ext.isEmpty ? "No Extension" : ext
        }
    }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f
    }()

    /// Makes a string safe to use as a single folder name.
    static func folderName(_ raw: String, fallback: String) -> String {
        var s = raw.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        if s.count > 60 { s = String(s.prefix(60)).trimmingCharacters(in: .whitespaces) }
        if s.isEmpty || s.lowercased() == "unknown" || s.lowercased() == "none" { return fallback }
        return s
    }

    /// Path of `url` relative to `base` ("" when they're the same folder).
    static func relativePath(of url: URL, to base: URL) -> String {
        let p = url.path, b = base.path
        if p == b { return "" }
        return p.hasPrefix(b + "/") ? String(p.dropFirst(b.count + 1)) : p
    }

    private static let overrides: [String: String] = [
        "dmg": "Installers", "pkg": "Installers", "mpkg": "Installers", "app": "Applications",
        "doc": "Documents", "docx": "Documents", "pages": "Documents", "rtf": "Documents",
        "odt": "Documents", "md": "Documents", "txt": "Documents",
        "xls": "Spreadsheets", "xlsx": "Spreadsheets", "numbers": "Spreadsheets", "csv": "Spreadsheets",
        "ppt": "Presentations", "pptx": "Presentations", "key": "Presentations",
        "pdf": "PDFs", "heic": "Images", "svg": "Images", "psd": "Images",
        "zip": "Archives", "rar": "Archives", "7z": "Archives", "tar": "Archives", "gz": "Archives",
        "ttf": "Fonts", "otf": "Fonts", "woff": "Fonts", "woff2": "Fonts",
    ]

    static func category(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        if let name = overrides[ext] { return name }
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return "Other" }
        if type.conforms(to: .image) { return "Images" }
        if type.conforms(to: .audio) { return "Audio" }
        if type.conforms(to: .audiovisualContent) { return "Videos" }
        if type.conforms(to: .pdf) { return "PDFs" }
        if type.conforms(to: .spreadsheet) { return "Spreadsheets" }
        if type.conforms(to: .presentation) { return "Presentations" }
        if type.conforms(to: .archive) { return "Archives" }
        if type.conforms(to: .sourceCode) || type.conforms(to: .script) { return "Code" }
        if type.conforms(to: .font) { return "Fonts" }
        if type.conforms(to: .text) || type.conforms(to: .compositeContent) { return "Documents" }
        return "Other"
    }

    // MARK: Moving

    /// Moves every included file into `scope/<destinationFolder>/`.
    static func apply(_ plan: [PlannedMove], in scope: URL, removeEmptyFolders: Bool, sourceRoots: [URL] = []) -> SortResult {
        var result = SortResult()
        var sourceDirs = Set<URL>()
        for move in plan where move.included {
            let destDir = scope.appendingPathComponent(move.destinationFolder, isDirectory: true)
            do {
                try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
                let target = uniqueURL(destDir.appendingPathComponent(move.fileName))
                try coordinatedMove(from: move.source, to: target)
                result.moves.append(CompletedMove(from: move.source, to: target, root: scope))
                sourceDirs.insert(move.source.deletingLastPathComponent())
            } catch {
                result.failures.append("\(move.fileName): \(error.localizedDescription)")
            }
        }
        if removeEmptyFolders {
            for dir in sourceDirs {
                // Tidy up inside whichever folder the file came from (never deleting that folder itself).
                let p = dir.standardizedFileURL.path
                let root = ([scope] + sourceRoots).first { p.hasPrefix($0.standardizedFileURL.path + "/") }
                if let root { removeEmptyAncestors(from: dir, within: root) }
            }
        }
        return result
    }

    /// Puts every file back where it was and removes folders left empty.
    static func undo(_ moves: [CompletedMove]) -> SortResult {
        var result = SortResult()
        var emptied: [(URL, URL)] = []
        for move in moves.reversed() {
            do {
                try fm.createDirectory(at: move.from.deletingLastPathComponent(), withIntermediateDirectories: true)
                let back = uniqueURL(move.from)
                try coordinatedMove(from: move.to, to: back)
                result.moves.append(CompletedMove(from: move.to, to: back, root: move.root))
                emptied.append((move.to.deletingLastPathComponent(), move.root))
            } catch {
                result.failures.append("\(move.to.lastPathComponent): \(error.localizedDescription)")
            }
        }
        for (dir, root) in emptied { removeEmptyAncestors(from: dir, within: root) }
        return result
    }

    /// Deletes `start` and its parents while they're empty, never touching `root` itself.
    private static func removeEmptyAncestors(from start: URL, within root: URL) {
        var dir = start.standardizedFileURL
        let stop = root.standardizedFileURL.path
        while dir.path.hasPrefix(stop + "/") && isEmptyFolder(dir) {
            try? fm.removeItem(at: dir)
            dir = dir.deletingLastPathComponent()
        }
    }

    private static func isEmptyFolder(_ dir: URL) -> Bool {
        guard let contents = try? fm.contentsOfDirectory(atPath: dir.path) else { return false }
        return contents.allSatisfy { $0 == ".DS_Store" }
    }

    /// NSFileCoordinator keeps iCloud Drive / File Provider folders consistent.
    private static func coordinatedMove(from src: URL, to dst: URL) throws {
        var coordError: NSError?
        var moveError: Error?
        NSFileCoordinator().coordinate(writingItemAt: src, options: .forMoving,
                                       writingItemAt: dst, options: .forReplacing,
                                       error: &coordError) { s, d in
            do { try fm.moveItem(at: s, to: d) } catch { moveError = error }
        }
        if let e = coordError ?? moveError { throw e }
    }

    /// "Report.pdf" -> "Report (2).pdf" if the name is already taken. Never overwrites.
    private static func uniqueURL(_ url: URL) -> URL {
        guard fm.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            let candidate = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }
}
