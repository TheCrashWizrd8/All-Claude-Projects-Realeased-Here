import Foundation
import NaturalLanguage

/// Turns a file's name + text into a vector using Apple's built-in sentence
/// embedding model (on-device, part of macOS, nothing to download).
enum Embedder {
    private static let model = NLEmbedding.sentenceEmbedding(for: .english)

    /// Apple's embedding model crashes if two threads use it at once (e.g. two windows
    /// analysing together), so calls take turns.
    private static let lock = NSLock()

    static func vector(fileName: String, excerpt: String) -> [Float]? {
        lock.lock()
        defer { lock.unlock() }
        guard let model else { return nil }
        var chunks: [(text: String, weight: Float)] = []
        let nameWords = humanize(fileName)
        if !nameWords.isEmpty { chunks.append((nameWords, 2)) }

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = excerpt
        var sentences: [String] = []
        tokenizer.enumerateTokens(in: excerpt.startIndex..<excerpt.endIndex) { range, _ in
            let s = excerpt[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if s.count > 15 { sentences.append(String(s.prefix(400))) }
            return sentences.count < 12
        }
        chunks += sentences.map { ($0, 1) }

        var sum = [Float](repeating: 0, count: model.dimension)
        var found = false
        for chunk in chunks {
            guard let v = model.vector(for: chunk.text) else { continue }
            for i in 0..<min(v.count, sum.count) { sum[i] += Float(v[i]) * chunk.weight }
            found = true
        }
        return found ? VectorCodec.normalized(sum) : nil
    }

    /// "Bio_unit3-CellQuiz.pdf" -> "Bio unit 3 Cell Quiz"
    static func humanize(_ fileName: String) -> String {
        let base = (fileName as NSString).deletingPathExtension
        var out = ""
        var previous: Character?
        for c in base {
            if c == "_" || c == "-" || c == "." {
                out.append(" ")
            } else {
                if let p = previous,
                   (p.isLowercase && c.isUppercase) || (p.isLetter && c.isNumber) || (p.isNumber && c.isLetter) {
                    out.append(" ")
                }
                out.append(c)
            }
            previous = c
        }
        return out.split(separator: " ").joined(separator: " ")
    }
}

struct LearnedExample: Codable {
    var vector: String
    var subject: String
    var unit: String
    var year: String
    var fileName: String
    var learnedAt: Date
}

struct Neighbor {
    let example: LearnedExample
    let similarity: Float
}

struct LearnedGuess {
    let info: SubjectInfo
    let confidence: Double
}

/// Everything you've sorted or corrected, remembered as (vector → label) pairs.
/// Stored in the app's own container (~/Library/Containers/…/Application Support/FileSorter).
final class LearnedMemory {
    /// One memory for the whole app, shared by every window.
    static let shared = LearnedMemory()

    private(set) var examples: [LearnedExample] = []
    private var vectors: [[Float]] = []
    private let maxExamples = 5000
    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FileSorter", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("memory.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([LearnedExample].self, from: data) {
            for example in saved {
                if let v = VectorCodec.decode(example.vector) {
                    examples.append(example)
                    vectors.append(v)
                }
            }
        }
    }

    var count: Int { examples.count }
    var labels: [SubjectInfo] { examples.map { SubjectInfo(subject: $0.subject, unit: $0.unit, year: $0.year) } }

    func add(vector: String, info: SubjectInfo, fileName: String) {
        guard let v = VectorCodec.decode(vector), !info.isUnsorted else { return }
        if let i = examples.firstIndex(where: { $0.vector == vector }) {
            examples.remove(at: i)
            vectors.remove(at: i)
        }
        examples.append(LearnedExample(vector: vector, subject: info.subjectFolder, unit: info.unitFolder,
                                       year: info.yearFolder, fileName: fileName, learnedAt: Date()))
        vectors.append(v)
        if examples.count > maxExamples {
            let extra = examples.count - maxExamples
            examples.removeFirst(extra)
            vectors.removeFirst(extra)
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(examples) { try? data.write(to: fileURL, options: .atomic) }
    }

    func forget() {
        examples = []
        vectors = []
        save()
    }

    func neighbors(of v: [Float], k: Int) -> [Neighbor] {
        vectors.indices
            .map { ($0, VectorCodec.similarity(v, vectors[$0])) }
            .sorted { $0.1 > $1.1 }
            .prefix(k)
            .map { Neighbor(example: examples[$0.0], similarity: $0.1) }
    }

    /// If the closest remembered files agree on a subject + unit, reuse it.
    func guess(for v: [Float], threshold: Double, yearMeaning: YearMeaning) -> LearnedGuess? {
        let near = neighbors(of: v, k: 7)
        guard let best = near.first, Double(best.similarity) >= threshold else { return nil }
        let floor = Float(threshold) - 0.08
        var weights: [String: Float] = [:]
        var total: Float = 0
        for n in near where n.similarity >= floor {
            weights[key(n.example), default: 0] += n.similarity
            total += n.similarity
        }
        guard total > 0, let top = weights.max(by: { $0.value < $1.value }) else { return nil }
        let share = top.value / total
        guard share >= 0.6 else { return nil }
        let winners = near.filter { key($0.example) == top.key }
        guard let example = winners.first?.example else { return nil }

        var year = ""
        if yearMeaning == .gradeLevel {
            // Same course is usually the same year level.
            let years = winners.map(\.example.year).filter { $0 != "Unknown Year" }
            year = Dictionary(grouping: years, by: { $0 }).max { $0.value.count < $1.value.count }?.key ?? ""
        }
        return LearnedGuess(info: SubjectInfo(subject: example.subject, unit: example.unit, year: year),
                            confidence: Double(best.similarity) * Double(share))
    }

    private func key(_ e: LearnedExample) -> String { (e.subject + "|" + e.unit).lowercased() }
}

/// Finds a year written in a file name or text.
enum YearHint {
    static func find(in text: String, meaning: YearMeaning) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        switch meaning {
        case .schoolPeriods:
            return nil
        case .calendar:
            let regex = try? NSRegularExpression(pattern: #"(?<!\d)(19[89]\d|20[0-4]\d)(?!\d)"#)
            guard let m = regex?.firstMatch(in: text, range: range), let r = Range(m.range, in: text) else { return nil }
            return String(text[r])
        case .gradeLevel:
            let regex = try? NSRegularExpression(pattern: #"(?i)\b(year|yr|grade|gr)\.?\s?(\d{1,2})\b"#)
            guard let m = regex?.firstMatch(in: text, range: range),
                  let w = Range(m.range(at: 1), in: text), let n = Range(m.range(at: 2), in: text) else { return nil }
            let word = text[w].lowercased().hasPrefix("y") ? "Year" : "Grade"
            return "\(word) \(Int(text[n]) ?? 0)"
        }
    }
}

/// Keeps names consistent: "maths", "Math" and "Mathematics" shouldn't become three folders.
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

    init(labels: [SubjectInfo]) {
        for label in labels where !label.isUnsorted { learn(label) }
    }

    func normalize(_ info: SubjectInfo) -> SubjectInfo {
        var subject = FileSorter.folderName(info.subject, fallback: "Unsorted")
        subject = Self.aliases[subject.lowercased()] ?? subject
        subject = match(subject, in: subjects)
        let unit = match(FileSorter.folderName(info.unit, fallback: "General"), in: units[subject] ?? [])
        return SubjectInfo(subject: subject, unit: unit, year: info.year)
    }

    mutating func learn(_ info: SubjectInfo) {
        let s = info.subjectFolder, u = info.unitFolder
        if !subjects.contains(s) { subjects.append(s) }
        if !(units[s] ?? []).contains(u) { units[s, default: []].append(u) }
    }

    private func match(_ name: String, in known: [String]) -> String {
        let key = Self.key(name)
        return known.first { Self.key($0) == key } ?? name
    }

    private static func key(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
