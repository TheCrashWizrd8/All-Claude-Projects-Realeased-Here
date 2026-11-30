import Foundation

/// Scores a file against the topics you listed for each subject and module.
/// Words that appear under several subjects (like "equations") count for less;
/// words in the file name count for more.
struct TopicMatcher {
    struct Ranked {
        let name: String
        let score: Double
        let hits: [String]
    }

    private let subjectPhrases: [String: [String]]          // subject -> all its phrases
    private let unitPhrases: [String: [String: [String]]]   // subject -> unit -> phrases
    private let weights: [String: Double]
    let subjectNames: [String]

    /// Words too general to tell subjects apart.
    private static let generic: Set<String> = [
        "analysis", "writing", "text", "texts", "report", "reports", "essay", "essays", "practical reports",
        "experiments", "worked solutions", "equations", "equation", "graphs", "energy", "forces", "reactions",
        "chemicals", "materials", "mechanics", "fields", "hsc", "notes", "homework", "questions", "industry",
        "communication", "teamwork", "investigation", "theatre", "events", "shows",
        "maximum", "minimum", "velocity", "motion", "effect", "force", "calculate", "explain", "describe",
    ]

    private static let aliases: [String: [String]] = [
        "mathematics": ["maths", "math", "mathematics", "maths advanced", "mathematics advanced"],
        "physics": ["physics", "phys"],
        "chemistry": ["chemistry", "chem"],
        "english": ["english", "english standard"],
        "engineering": ["engineering", "engineering studies", "engg"],
        "entertainment": ["entertainment", "vet entertainment", "live production"],
    ]

    init(course: Course) {
        var subjects: [String: [String]] = [:]
        var units: [String: [String: [String]]] = [:]
        var names: [String] = []
        for subject in course.subjects {
            let name = subject.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            names.append(name)
            var all = Set(Self.phrases(subject.topics) + [Self.normalize(name)] + (Self.aliases[name.lowercased()] ?? []))
            for unit in subject.units {
                let unitName = unit.name.trimmingCharacters(in: .whitespaces)
                guard !unitName.isEmpty else { continue }
                let p = Set(Self.phrases(unit.topics) + [Self.normalize(Self.stripNumber(unitName))])
                units[name, default: [:]][unitName] = Array(p)
                all.formUnion(p)
            }
            subjects[name] = Array(all)
        }
        // How many subjects use each phrase: shared words are weaker evidence.
        var df: [String: Int] = [:]
        for phrases in subjects.values { for p in phrases { df[p, default: 0] += 1 } }
        var w: [String: Double] = [:]
        for (p, n) in df {
            if p.isEmpty || Self.generic.contains(p) || p.count < 3 { w[p] = 0; continue }
            let multiWord = p.contains(" ") ? 1.5 : 1.0
            w[p] = multiWord / Double(n * n)
        }
        subjectPhrases = subjects
        unitPhrases = units
        weights = w
        subjectNames = names
    }

    func rankSubjects(fileName: String, text: String) -> [Ranked] {
        let (t, n) = (Self.normalize(text, padded: true), Self.normalize(Embedder.humanize(fileName), padded: true))
        return subjectNames.map { score($0, phrases: subjectPhrases[$0] ?? [], text: t, name: n) }
            .sorted { $0.score > $1.score }
    }

    func rankUnits(of subject: String, fileName: String, text: String) -> [Ranked] {
        let (t, n) = (Self.normalize(text, padded: true), Self.normalize(Embedder.humanize(fileName), padded: true))
        return (unitPhrases[subject] ?? [:]).map { score($0.key, phrases: $0.value, text: t, name: n) }
            .sorted { $0.score > $1.score }
    }

    private func score(_ name: String, phrases: [String], text: String, name fileName: String) -> Ranked {
        var total = 0.0
        var hits: [String] = []
        for p in phrases {
            let weight = weights[p] ?? 0
            guard weight > 0 else { continue }
            let inText = min(Self.count(p, in: text), 3)
            let inName = min(Self.count(p, in: fileName), 1)
            guard inText + inName > 0 else { continue }
            total += weight * Double(inText + 3 * inName)
            hits.append(inText > 1 ? "\(p) ×\(inText)" : p)
        }
        return Ranked(name: name, score: total, hits: hits)
    }

    // MARK: Text helpers

    static func normalize(_ s: String, padded: Bool = false) -> String {
        let mapped = s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
        let collapsed = String(mapped).split(separator: " ").joined(separator: " ")
        return padded ? " \(collapsed) " : collapsed
    }

    static func phrases(_ topics: String) -> [String] {
        topics.split(separator: ",").map { normalize(String($0)) }.filter { !$0.isEmpty }
    }

    /// "Module 7 - The Nature of Light" -> "The Nature of Light"
    static func stripNumber(_ unit: String) -> String {
        if let r = unit.range(of: #"^(module|unit|topic)\s*\d+\s*[-–:]\s*"#, options: [.regularExpression, .caseInsensitive]) {
            return String(unit[r.upperBound...])
        }
        return unit
    }

    /// Whole-word occurrences, allowing simple plurals.
    static func count(_ phrase: String, in padded: String) -> Int {
        var variants: Set<String> = [phrase, phrase + "s", phrase + "es"]
        if phrase.hasSuffix("es") && phrase.count > 5 { variants.insert(String(phrase.dropLast(2))) }
        if phrase.hasSuffix("s") && phrase.count > 4 { variants.insert(String(phrase.dropLast())) }
        var n = 0
        for v in variants { n += padded.components(separatedBy: " \(v) ").count - 1 }
        return n
    }
}

/// Decides subject, then module: by your topic words when they're clear, otherwise by asking
/// the AI two small questions (subject first, then module), showing it the evidence.
enum CoursePipeline {
    /// Bump when the method improves, so older AI labels are redone automatically.
    static let version = 2

    struct Result {
        var info: SubjectInfo
        var source: LabelSource
        var confidence: Double?
        var note: String
    }

    static func classify(fileName: String, excerpt: String, course: Course, similar: [String],
                         yearMeaning: YearMeaning, classifier: (any SubjectClassifier)?) async throws -> Result? {
        let matcher = TopicMatcher(course: course)
        let subjects = matcher.rankSubjects(fileName: fileName, text: excerpt)
        guard let top = subjects.first else { return nil }
        let second = subjects.dropFirst().first?.score ?? 0
        var usedAI = false
        var year = ""

        // Stage 1: subject.
        var subject: String
        var confidence = top.score / max(top.score + second, 0.001)
        let candidates = subjects.filter { $0.score > 0 }
        if top.score >= 2 && top.score >= 2 * max(second, 0.5) {
            subject = top.name
        } else if candidates.count == 1 && top.score >= 1 {
            subject = top.name // only one subject has any evidence
        } else if let classifier {
            usedAI = true
            // Only offer the subjects the topic words point to (small models do much better with fewer options).
            let options = candidates.count >= 2 ? candidates.prefix(3).map(\.name) : matcher.subjectNames
            let descriptions = options.map { name -> String in
                let s = course.subjects.first { $0.name == name }
                let units = s?.units.map(\.name).joined(separator: "; ") ?? ""
                let topics = s?.topics ?? ""
                return "\(name) (modules: \(units)\(topics.isEmpty ? "" : "; about: \(topics)"))"
            }
            let input = ClassifierInput(fileName: fileName, excerpt: excerpt, knownSubjects: [], knownUnits: [:],
                                        similar: similar, yearMeaning: yearMeaning,
                                        evidence: evidence(subjects))
            let answer: (choice: String, year: String)
            do { answer = try await classifier.choose(input, options: options, descriptions: descriptions) }
            catch where top.score > 0 { answer = (top.name, "") } // AI failed: fall back to the topic words
            year = answer.year
            if let picked = options.first(where: { TopicMatcher.normalize($0) == TopicMatcher.normalize(answer.choice) }) {
                subject = picked
                confidence = 0.6
            } else if top.score > 0 {
                // "Not schoolwork", but topic words were found: go with the evidence.
                subject = top.name
                confidence = 0.4
            } else {
                return Result(info: SubjectInfo(subject: "Unsorted", unit: "", year: year), source: .ai, confidence: nil,
                              note: "AI: not schoolwork")
            }
        } else if top.score > 0 {
            subject = top.name
        } else {
            return nil // no evidence and no AI available
        }

        // Stage 2: module within that subject.
        let units = matcher.rankUnits(of: subject, fileName: fileName, text: excerpt)
        var unit = "General"
        if let topU = units.first {
            let secondU = units.dropFirst().first?.score ?? 0
            if topU.score >= 1.5 && topU.score >= 2 * max(secondU, 0.5) {
                unit = topU.name
            } else if let classifier, units.count > 1 {
                usedAI = true
                let s = course.subjects.first { $0.name == subject }
                let names = (s?.units.map(\.name) ?? []) + ["General"]
                let descriptions = names.map { n -> String in
                    if n == "General" { return "General (course outlines, exams covering several modules, whole-subject material)" }
                    let topics = s?.units.first { $0.name == n }?.topics ?? ""
                    return topics.isEmpty ? n : "\(n) (topics: \(topics))"
                }
                let input = ClassifierInput(fileName: fileName, excerpt: excerpt, knownSubjects: [], knownUnits: [:],
                                            similar: similar, yearMeaning: yearMeaning,
                                            evidence: evidence(units))
                let answer: (choice: String, year: String)
                do { answer = try await classifier.choose(input, options: names, descriptions: descriptions) }
                catch { answer = (topU.score > 0 ? topU.name : "General", "") } // AI failed: use the topic words
                if year.isEmpty { year = answer.year }
                unit = names.first { TopicMatcher.normalize($0) == TopicMatcher.normalize(answer.choice) } ?? (topU.score > 0 ? topU.name : "General")
            } else if topU.score > 0 {
                unit = topU.name
            }
        }

        let note = top.hits.prefix(4).joined(separator: ", ")
        return Result(info: SubjectInfo(subject: subject, unit: unit, year: year),
                      source: usedAI ? .ai : .topics,
                      confidence: usedAI ? nil : confidence,
                      note: note)
    }

    private static func evidence(_ ranked: [TopicMatcher.Ranked]) -> String {
        ranked.filter { $0.score > 0 }.prefix(4)
            .map { "\($0.name): \($0.hits.prefix(5).joined(separator: ", "))" }
            .joined(separator: "; ")
    }
}
