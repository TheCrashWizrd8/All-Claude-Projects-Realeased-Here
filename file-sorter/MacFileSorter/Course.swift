import Foundation

/// One unit of a subject, e.g. "Unit 3 - Digital Systems" with topics "binary, logic gates, circuits".
struct CourseUnit: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// Key topics, in your own words. Shown to the AI so it can tell units apart.
    var topics: String = ""
}

struct CourseSubject: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var units: [CourseUnit] = []
    /// Words that describe the whole subject (optional), e.g. "electronics, circuits, coding".
    var topics: String = ""
}

/// Your subjects and their units. When set up, the AI must pick from this list,
/// so it can't invent new subjects or 50 different units.
struct Course {
    let subjects: [CourseSubject]

    struct Choice: Hashable {
        let label: String       // what the AI picks, e.g. "Engineering › Unit 3 - Digital Systems"
        let info: SubjectInfo
        let description: String // label + topics, shown in the prompt
    }

    static let notSchoolwork = "Not schoolwork / can't tell"

    var isEmpty: Bool { subjects.allSatisfy { $0.name.trimmingCharacters(in: .whitespaces).isEmpty } }

    var choices: [Choice] {
        var list: [Choice] = []
        for subject in subjects {
            let s = subject.name.trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty else { continue }
            let subjectTopics = subject.topics.trimmingCharacters(in: .whitespaces)
            for unit in subject.units {
                let u = unit.name.trimmingCharacters(in: .whitespaces)
                guard !u.isEmpty else { continue }
                let label = "\(s) › \(u)"
                let topics = [unit.topics, subjectTopics].map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }.joined(separator: "; ")
                list.append(Choice(label: label, info: SubjectInfo(subject: s, unit: u, year: ""),
                                   description: topics.isEmpty ? label : "\(label) (topics: \(topics))"))
            }
            // Course outlines, timetables etc. that belong to the subject but no single unit.
            let general = "\(s) › General"
            list.append(Choice(label: general, info: SubjectInfo(subject: s, unit: "General", year: ""),
                               description: subjectTopics.isEmpty
                                   ? "\(general) (course outlines, whole-subject material)"
                                   : "\(general) (whole-subject material; subject topics: \(subjectTopics))"))
        }
        return list
    }

    /// Does this label belong to the course? (AI labels that don't are redone.)
    func contains(_ info: SubjectInfo) -> Bool {
        if info.isUnsorted { return true }
        let key = Self.key(info.subjectFolder) + "|" + Self.key(info.unitFolder)
        return choices.contains { Self.key($0.info.subjectFolder) + "|" + Self.key($0.info.unitFolder) == key }
    }

    /// Maps the AI's answer back to a label (tolerant of small spelling differences).
    func info(forChoice answer: String) -> SubjectInfo {
        let all = choices
        if let exact = all.first(where: { $0.label == answer }) { return exact.info }
        let k = Self.key(answer)
        if let loose = all.first(where: { Self.key($0.label) == k })
            ?? all.first(where: { k.contains(Self.key($0.label)) || Self.key($0.label).contains(k) && !k.isEmpty }) {
            return loose.info
        }
        return SubjectInfo(subject: "Unsorted", unit: "", year: "")
    }

    private static func key(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// Builds a course from folders that already exist, e.g. English/Unit 1, English/Unit 2 …
    static func fromFolders(_ root: FolderNode) -> [CourseSubject] {
        root.children.compactMap { subject in
            let units = subject.children
                .filter { !$0.name.lowercased().hasPrefix("general") && $0.name.range(of: #"^\d{4}"#, options: .regularExpression) == nil }
                .map { CourseUnit(name: $0.name) }
            return units.isEmpty ? nil : CourseSubject(name: subject.name, units: units)
        }
    }
}
