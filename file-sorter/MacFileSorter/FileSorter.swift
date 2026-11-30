import Foundation
import UniformTypeIdentifiers

enum SortMode: String, CaseIterable, Identifiable {
    case subject = "Subject (AI)"
    case type = "Type"
    case month = "Month"
    case fileExtension = "Extension"
    var id: String { rawValue }

    var explanation: String {
        switch self {
        case .subject: return "A local AI model reads each file and sorts it into Subject › Unit › Year"
        case .type: return "Images, Documents, Videos, Archives…"
        case .month: return "Folders like 2026-11, by last-modified date"
        case .fileExtension: return "Folders like PDF, JPG, ZIP"
        }
    }
}

/// Subject / unit / year chosen for one file (by the AI, or edited by you).
struct SubjectInfo: Codable, Hashable {
    var subject: String
    var unit: String
    var year: String

    /// Nested folder path, e.g. "Biology/Unit 3 - Genetics/2025".
    var path: String {
        [FileSorter.folderName(subject, fallback: "Unsorted"),
         FileSorter.folderName(unit, fallback: "General"),
         FileSorter.folderName(year, fallback: "Unknown Year")].joined(separator: "/")
    }
}

struct LooseFile {
    let url: URL
    let modified: Date
}

struct PlannedMove: Identifiable, Hashable {
    let id = UUID()
    let source: URL
    var folder: String = ""
    var info: SubjectInfo? = nil
    var destinationFolder: String { info?.path ?? folder }
    var fileName: String { source.lastPathComponent }
}

struct CompletedMove: Hashable {
    let from: URL
    let to: URL
}

struct SortResult {
    var moves: [CompletedMove] = []
    var failures: [String] = []
}

enum FileSorter {
    private static let fm = FileManager.default

    // MARK: Scanning (read-only)

    /// Files at the top level of `folder`. Subfolders (including ones we created
    /// earlier) and hidden files are left alone.
    static func looseFiles(in folder: URL) throws -> [LooseFile] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey]
        let items = try fm.contentsOfDirectory(at: folder,
                                               includingPropertiesForKeys: keys,
                                               options: [.skipsHiddenFiles])
        return items.compactMap { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            // Skip plain folders, but treat packages (.app, .pages bundles) as files.
            if values?.isDirectory == true && values?.isPackage != true { return nil }
            if url.pathExtension.lowercased() == "icloud" { return nil } // iCloud placeholder stubs
            return LooseFile(url: url, modified: values?.contentModificationDate ?? Date())
        }
        .sorted { $0.url.lastPathComponent.lowercased() < $1.url.lastPathComponent.lowercased() }
    }

    /// Names of the existing subfolders of `folder` (used to keep AI names consistent).
    static func subfolderNames(of folder: URL) -> [String] {
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                 options: [.skipsHiddenFiles])) ?? []
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(\.lastPathComponent)
            .sorted()
    }

    /// Plans for the non-AI modes. (Subject mode is planned by SorterModel.)
    static func plan(folder: URL, mode: SortMode) throws -> [PlannedMove] {
        try looseFiles(in: folder).map { file in
            let dest: String
            switch mode {
            case .subject, .type:
                dest = category(for: file.url)
            case .month:
                dest = monthFormatter.string(from: file.modified)
            case .fileExtension:
                let ext = file.url.pathExtension.uppercased()
                dest = ext.isEmpty ? "No Extension" : ext
            }
            return PlannedMove(source: file.url, folder: dest)
        }
        .sorted { ($0.destinationFolder, $0.fileName.lowercased()) < ($1.destinationFolder, $1.fileName.lowercased()) }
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

    static func apply(_ plan: [PlannedMove], in folder: URL) -> SortResult {
        var result = SortResult()
        for move in plan {
            let destDir = folder.appendingPathComponent(move.destinationFolder, isDirectory: true)
            do {
                try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
                let target = uniqueURL(destDir.appendingPathComponent(move.fileName))
                try coordinatedMove(from: move.source, to: target)
                result.moves.append(CompletedMove(from: move.source, to: target))
            } catch {
                result.failures.append("\(move.fileName): \(error.localizedDescription)")
            }
        }
        return result
    }

    /// Puts every file back where it was and removes folders left empty
    /// (including nested Subject/Unit/Year folders).
    static func undo(_ moves: [CompletedMove]) -> SortResult {
        var result = SortResult()
        var emptied: [(dir: URL, root: URL)] = []
        for move in moves.reversed() {
            do {
                let back = uniqueURL(move.from)
                try coordinatedMove(from: move.to, to: back)
                result.moves.append(CompletedMove(from: move.to, to: back))
                emptied.append((move.to.deletingLastPathComponent(), move.from.deletingLastPathComponent()))
            } catch {
                result.failures.append("\(move.to.lastPathComponent): \(error.localizedDescription)")
            }
        }
        for (start, root) in emptied {
            var dir = start.standardizedFileURL
            let stop = root.standardizedFileURL
            while dir.path.hasPrefix(stop.path + "/") && isEmptyFolder(dir) {
                try? fm.removeItem(at: dir)
                dir = dir.deletingLastPathComponent()
            }
        }
        return result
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
