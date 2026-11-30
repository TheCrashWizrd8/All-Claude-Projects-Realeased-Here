import CoreServices
import Darwin
import Foundation
import ImageIO
import PDFKit

/// Works out when a piece of work was really done, so it lands in the right school year.
/// A file's Finder dates get reset whenever it's copied, synced or downloaded again, so the
/// dates saved *inside* the document (and dates written on it) are usually more reliable.
struct WorkDate: Equatable {
    var date: Date?
    /// A school year written on the file itself, e.g. "Year 11" (matches one of your school years).
    var writtenYear: String?
    /// Where it came from, in plain words, e.g. "document's created date".
    var reason: String

    static let version = 1
}

enum DocumentDates {
    /// The earliest and latest plausible dates for schoolwork.
    static func plausible(_ d: Date, now: Date = Date()) -> Bool {
        d > SchoolYears.date(2005, 1, 1) && d < now.addingTimeInterval(86_400 * 2)
    }

    static func find(url: URL, fileName: String, excerpt: String, created: Date, modified: Date,
                     periods: [SchoolPeriod]) -> WorkDate {
        // 1. A school year written in the name or on the page ("Year 11 Chemistry …").
        if let written = writtenYear(in: fileName, periods: periods) ?? writtenYear(in: String(excerpt.prefix(600)), periods: periods) {
            return WorkDate(date: nil, writtenYear: written, reason: "“\(written)” is written on it")
        }
        // 2. A date written near the top ("Date: 3/3/2027", "Due 14 March 2027").
        if let d = writtenDate(in: String(excerpt.prefix(800))) {
            return WorkDate(date: d, reason: "a date written on it")
        }
        // 3. Dates saved inside the document by Word, Pages, PDF apps or the camera.
        let diskEarliest = min(created, modified)
        if let inner = internalDates(url) {
            let latestOK = modified.addingTimeInterval(86_400 * 2)
            let made = inner.created.flatMap { plausible($0) && $0 <= latestOK ? $0 : nil }
            let edited = inner.modified.flatMap { plausible($0) && $0 <= latestOK ? $0 : nil }
            if let best = pick(created: made, modified: edited) {
                // Something you downloaded long after it was written (a teacher's old worksheet):
                // what matters is when you got it.
                if isDownloaded(url) && diskEarliest.timeIntervalSince(best) > 86_400 * 60 {
                    return WorkDate(date: diskEarliest, reason: "when you downloaded it")
                }
                return WorkDate(date: best, reason: best == made ? "document's created date" : "document's last-edited date")
            }
        }
        // 4. Fall back to the Finder dates.
        return WorkDate(date: diskEarliest, reason: "file dates")
    }

    /// When the document was started, unless it's an old template reused much later.
    static func pick(created: Date?, modified: Date?) -> Date? {
        guard let created else { return modified }
        if let modified, modified.timeIntervalSince(created) > 86_400 * 400 { return modified }
        return created
    }

    /// "Year 11", "Yr 12", "Year12" → the matching school year name, if you have one by that name.
    static func writtenYear(in text: String, periods: [SchoolPeriod]) -> String? {
        let regex = try? NSRegularExpression(pattern: #"(?i)\b(?:year|yr)\.?\s?(\d{1,2})\b"#)
        let range = NSRange(text.startIndex..., in: text)
        for m in regex?.matches(in: text, range: range) ?? [] {
            guard let r = Range(m.range(at: 1), in: text), let n = Int(text[r]) else { continue }
            if let p = periods.first(where: { yearNumber($0.name) == n }) { return p.name }
        }
        return nil
    }

    private static func yearNumber(_ name: String) -> Int? {
        let regex = try? NSRegularExpression(pattern: #"(?i)\b(?:year|yr|grade)\s?(\d{1,2})\b"#)
        guard let m = regex?.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let r = Range(m.range(at: 1), in: name) else { return nil }
        return Int(name[r])
    }

    /// The first full date (with a year) written in the text.
    static func writtenDate(in text: String) -> Date? {
        guard !text.isEmpty, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        let yearInMatch = try? NSRegularExpression(pattern: #"(?<!\d)(\d{4}|\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2})(?!\d)"#)
        for m in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            // Written dates can be in the future (a due date on a handout), up to about a year.
            guard let d = m.date, plausible(d, now: Date().addingTimeInterval(86_400 * 400)),
                  let r = Range(m.range, in: text) else { continue }
            // Only dates that actually say the year (the detector guesses missing years).
            let s = String(text[r])
            if yearInMatch?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil { return d }
        }
        return nil
    }

    // MARK: Dates saved inside files

    static func internalDates(_ url: URL) -> (created: Date?, modified: Date?)? {
        let ext = url.pathExtension.lowercased()
        var result: (created: Date?, modified: Date?)?
        switch ext {
        case "pdf":
            if let attrs = PDFDocument(url: url)?.documentAttributes {
                result = (attrs[PDFDocumentAttribute.creationDateAttribute] as? Date,
                          attrs[PDFDocumentAttribute.modificationDateAttribute] as? Date)
            }
        case "docx", "pptx", "xlsx", "docm", "pptm", "xlsm":
            if let xml = unzipText(url, entry: "docProps/core.xml") { result = officeDates(xml) }
        case "jpg", "jpeg", "heic", "png", "tif", "tiff":
            if let d = photoDate(url) { result = (d, nil) }
        default:
            break
        }
        if result?.created == nil && result?.modified == nil {
            // Spotlight knows the content date of many other kinds (Pages, Keynote, audio…).
            if let item = MDItemCreateWithURL(nil, url as CFURL),
               let d = MDItemCopyAttribute(item, kMDItemContentCreationDate) as? Date {
                // Spotlight copies the Finder date when it knows nothing better; skip that.
                let finder = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
                if finder.map({ abs($0.timeIntervalSince(d)) > 60 }) ?? true { result = (d, nil) }
            }
        }
        return result?.created == nil && result?.modified == nil ? nil : result
    }

    /// Reads <dcterms:created> and <dcterms:modified> from an Office file's core.xml.
    static func officeDates(_ xml: String) -> (created: Date?, modified: Date?) {
        func tag(_ name: String) -> Date? {
            let regex = try? NSRegularExpression(pattern: "<dcterms:\(name)[^>]*>([^<]+)</dcterms:\(name)>")
            guard let m = regex?.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
                  let r = Range(m.range(at: 1), in: xml) else { return nil }
            let f = ISO8601DateFormatter()
            let s = xml[r].trimmingCharacters(in: .whitespaces)
            if let d = f.date(from: s) { return d }
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f.date(from: s)
        }
        return (tag("created"), tag("modified"))
    }

    private static func photoDate(_ url: URL) -> Date? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let s = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: s)
    }

    private static func unzipText(_ url: URL, entry: String) -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        task.arguments = ["-p", url.path, entry]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return task.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }

    /// Downloaded files carry a "where from" note (browser, Mail, AirDrop).
    static func isDownloaded(_ url: URL) -> Bool {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return getxattr(path, "com.apple.metadata:kMDItemWhereFroms", nil, 0, 0, 0) > 0
                || getxattr(path, "com.apple.quarantine", nil, 0, 0, 0) > 0
        }
    }
}
