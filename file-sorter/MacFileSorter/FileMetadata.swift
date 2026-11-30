import Accelerate
import Darwin
import Foundation

enum LabelSource: String, Codable {
    case ai        // the language model decided
    case similar   // copied from very similar files you'd already sorted
    case user      // you set it
    case topics    // matched by the topic words you listed for a module (no AI needed)

    var badge: String {
        switch self {
        case .ai: return "AI"
        case .similar: return "Learned"
        case .user: return "You"
        case .topics: return "Topics"
        }
    }
}

/// The small label stored on each file.
struct FileMeta: Codable, Hashable {
    var version: Int
    var subject: String
    var unit: String
    var year: String
    var source: LabelSource
    var confidence: Double?
    /// What the file is about, as 512 numbers (int8, base64). Similar files have similar vectors.
    var vector: String?
    /// Size + modified time when labelled, so changed files get re-analysed.
    var contentKey: String
    /// Pinned files are never moved.
    var pinned: Bool
    /// True if you typed the year yourself (then school-year dates don't override it).
    var yearByUser: Bool?
    /// Which version of the sorting method made this label (older AI labels get redone).
    var pipeline: Int?
    /// When the work was really done (from dates inside the document or written on it).
    var workDate: Date?
    /// A school year written on the file, e.g. "Year 11".
    var writtenYear: String?
    /// Where the date came from, e.g. "document's created date".
    var dateFrom: String?
    /// Which version of the date reader filled in the fields above.
    var dateVersion: Int?
    var labeledAt: Date

    init(subject: String, unit: String, year: String, source: LabelSource, confidence: Double?,
         vector: String?, contentKey: String, pinned: Bool, labeledAt: Date = Date()) {
        self.version = 1
        self.subject = subject
        self.unit = unit
        self.year = year
        self.source = source
        self.confidence = confidence
        self.vector = vector
        self.contentKey = contentKey
        self.pinned = pinned
        self.labeledAt = labeledAt
    }

    var info: SubjectInfo { SubjectInfo(subject: subject, unit: unit, year: year) }

    static func contentKey(size: Int, modified: Date) -> String {
        "\(size)-\(Int(modified.timeIntervalSince1970))"
    }
}

/// Reads and writes the label as an extended attribute on the file itself.
/// It travels with the file when it's moved, and needs no special permissions.
/// The "#S" suffix asks macOS to keep it when the file syncs through iCloud Drive.
enum MetaStore {
    static let attributeName = "com.filesorter.label#S"

    static func read(_ url: URL) -> FileMeta? {
        url.withUnsafeFileSystemRepresentation { path -> FileMeta? in
            guard let path else { return nil }
            let size = getxattr(path, attributeName, nil, 0, 0, 0)
            guard size > 0, size < 64_000 else { return nil }
            var data = Data(count: size)
            let read = data.withUnsafeMutableBytes { getxattr(path, attributeName, $0.baseAddress, size, 0, 0) }
            guard read == size else { return nil }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970
            return try? decoder.decode(FileMeta.self, from: data)
        }
    }

    @discardableResult
    static func write(_ meta: FileMeta, to url: URL) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(meta) else { return false }
        return url.withUnsafeFileSystemRepresentation { path -> Bool in
            guard let path else { return false }
            return data.withUnsafeBytes { setxattr(path, attributeName, $0.baseAddress, data.count, 0, 0) } == 0
        }
    }

    static func remove(from url: URL) {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return }
            _ = removexattr(path, attributeName, 0)
        }
    }
}

/// Packs a vector into 1 byte per number so the label stays small (~700 characters).
enum VectorCodec {
    static func encode(_ v: [Float]) -> String {
        let bytes = v.map { UInt8(bitPattern: Int8(clamping: Int(($0 * 127).rounded()))) }
        return Data(bytes).base64EncodedString()
    }

    static func decode(_ s: String) -> [Float]? {
        guard let data = Data(base64Encoded: s), !data.isEmpty else { return nil }
        return normalized(data.map { Float(Int8(bitPattern: $0)) / 127 })
    }

    static func normalized(_ v: [Float]) -> [Float] {
        let length = sqrt(vDSP.sumOfSquares(v))
        return length > 0 ? vDSP.divide(v, length) : v
    }

    /// Cosine similarity of two normalised vectors: 1 = same topic, 0 = unrelated.
    static func similarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        return vDSP.dot(a, b)
    }
}

extension FileMeta {
    mutating func apply(_ when: WorkDate) {
        workDate = when.date
        writtenYear = when.writtenYear
        dateFrom = when.reason
        dateVersion = WorkDate.version
    }
}
