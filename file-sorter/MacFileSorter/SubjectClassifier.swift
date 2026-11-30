import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum AIEngine: String, CaseIterable, Identifiable {
    case apple = "Apple Intelligence"
    case ollama = "Ollama"
    var id: String { rawValue }
}

enum YearMeaning: String, CaseIterable, Identifiable {
    case calendar = "Calendar year"
    case gradeLevel = "School year / grade"
    case schoolPeriods = "My school years (by date)"
    var id: String { rawValue }
}

struct ClassifierInput {
    let fileName: String
    let excerpt: String
    let knownSubjects: [String]
    let knownUnits: [String: [String]]
    /// Files you've already sorted that look similar, e.g. "quiz2.pdf → Biology › Genetics".
    let similar: [String]
    let yearMeaning: YearMeaning
}

struct ClassifierError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

protocol SubjectClassifier: Sendable {
    /// Throws a readable error if the model can't be used right now.
    func checkAvailability() async throws
    func classify(_ input: ClassifierInput) async throws -> SubjectInfo
}

// MARK: - Prompt (shared by both engines)

enum Prompt {
    static func instructions(_ year: YearMeaning) -> String {
        let yearRule: String
        switch year {
        case .calendar:
            yearRule = """
            year: the calendar year the work is from, as 4 digits (e.g. 2025). For an academic \
            year write it like 2024-2025. Only use a year that is clearly stated in the name or text; \
            otherwise write Unknown.
            """
        case .schoolPeriods:
            yearRule = "year: always write Unknown. The app works out the school year from the file's date."
        case .gradeLevel:
            yearRule = """
            year: the school year or grade level, written like "Year 10" or "Grade 7". Only use \
            one that is clearly stated or strongly implied; otherwise write Unknown.
            """
        }
        return """
        You organise a student's school files into folders. For each file you get its name and an \
        excerpt of its contents. Reply with:
        subject: the broad school subject, e.g. Mathematics, Biology, Chemistry, Physics, English, \
        History, Geography, Computer Science, Economics, Art, Music, French, Spanish. Write Unknown \
        if the file is not schoolwork or you can't tell.
        unit: the unit, chapter or topic within that subject, 1-5 words, e.g. "Quadratic Equations", \
        "Cell Biology", "World War II". If a unit number is given, include it like "Unit 3 - Genetics". \
        Write Unknown if you can't tell.
        \(yearRule)
        Use Title Case and short names that work as folder names. If an existing subject or unit \
        from the lists fits, reuse that exact name instead of inventing a new spelling.
        """
    }

    static func request(_ input: ClassifierInput) -> String {
        var lines = ["File name: \(input.fileName)"]
        if !input.knownSubjects.isEmpty {
            lines.append("Existing subjects: " + input.knownSubjects.prefix(40).joined(separator: ", "))
        }
        let units = input.knownUnits.sorted { $0.key < $1.key }.prefix(20)
            .map { "\($0.key): \($0.value.prefix(15).joined(separator: ", "))" }
        if !units.isEmpty { lines.append("Existing units:\n" + units.joined(separator: "\n")) }
        if !input.similar.isEmpty {
            lines.append("Similar files the student already filed (follow these unless the contents clearly differ):\n"
                         + input.similar.map { "- " + $0 }.joined(separator: "\n"))
        }
        lines.append("Contents excerpt:\n\"\"\"\n\(input.excerpt.isEmpty ? "(no readable text)" : input.excerpt)\n\"\"\"")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Apple Intelligence (on-device, macOS 26+)

#if canImport(FoundationModels)
@available(macOS 26.0, *)
@Generable
struct GeneratedSubject {
    @Guide(description: "Broad school subject, e.g. Mathematics, Biology, History, or Unknown")
    var subject: String
    @Guide(description: "Unit or topic within the subject, 1-5 words, or Unknown")
    var unit: String
    @Guide(description: "Year as instructed, or Unknown")
    var year: String
}

@available(macOS 26.0, *)
struct AppleClassifier: SubjectClassifier {
    func checkAvailability() async throws {
        switch SystemLanguageModel.default.availability {
        case .available:
            return
        case .unavailable(.deviceNotEligible):
            throw ClassifierError(message: "This Mac doesn't support Apple Intelligence. Switch the AI engine to Ollama.")
        case .unavailable(.appleIntelligenceNotEnabled):
            throw ClassifierError(message: "Turn on Apple Intelligence in System Settings → Apple Intelligence & Siri, then try again.")
        case .unavailable(.modelNotReady):
            throw ClassifierError(message: "The Apple Intelligence model is still downloading. Try again in a few minutes.")
        case .unavailable:
            throw ClassifierError(message: "Apple Intelligence isn't available right now.")
        }
    }

    func classify(_ input: ClassifierInput) async throws -> SubjectInfo {
        let session = LanguageModelSession(instructions: Prompt.instructions(input.yearMeaning))
        let response = try await session.respond(to: Prompt.request(input),
                                                 generating: GeneratedSubject.self,
                                                 options: GenerationOptions(temperature: 0))
        let r = response.content
        return SubjectInfo(subject: r.subject, unit: r.unit, year: r.year)
    }
}
#endif

// MARK: - Ollama (local server on this Mac)

struct OllamaClassifier: SubjectClassifier {
    let model: String
    private let base = URL(string: "http://127.0.0.1:11434")!

    func checkAvailability() async throws {
        struct Tags: Decodable { struct Model: Decodable { let name: String }; let models: [Model] }
        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(from: base.appendingPathComponent("api/tags"))
        } catch {
            throw ClassifierError(message: "Ollama isn't running. Install it from ollama.com (drag it to Applications), open it, then try again.")
        }
        let tags = try JSONDecoder().decode(Tags.self, from: data)
        guard tags.models.contains(where: { $0.name == model || $0.name.hasPrefix(model + ":") }) else {
            throw ClassifierError(message: "The model \"\(model)\" isn't downloaded. In Terminal run:  ollama pull \(model)")
        }
    }

    func classify(_ input: ClassifierInput) async throws -> SubjectInfo {
        let schema: [String: Any] = [
            "type": "object",
            "properties": ["subject": ["type": "string"], "unit": ["type": "string"], "year": ["type": "string"]],
            "required": ["subject", "unit", "year"],
        ]
        let body: [String: Any] = [
            "model": model,
            "system": Prompt.instructions(input.yearMeaning),
            "prompt": Prompt.request(input),
            "format": schema,
            "stream": false,
            "options": ["temperature": 0],
        ]
        var request = URLRequest(url: base.appendingPathComponent("api/generate"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 180

        let (data, _) = try await URLSession.shared.data(for: request)
        struct Reply: Decodable { let response: String?; let error: String? }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        if let error = reply.error { throw ClassifierError(message: "Ollama: \(error)") }
        guard let json = reply.response?.data(using: .utf8) else {
            throw ClassifierError(message: "Ollama returned an empty answer.")
        }
        return try JSONDecoder().decode(SubjectInfo.self, from: json)
    }
}

// MARK: - Factory

enum Classifiers {
    static func make(_ engine: AIEngine, ollamaModel: String) throws -> any SubjectClassifier {
        switch engine {
        case .ollama:
            return OllamaClassifier(model: ollamaModel.trimmingCharacters(in: .whitespaces))
        case .apple:
            #if canImport(FoundationModels)
            if #available(macOS 26.0, *) { return AppleClassifier() }
            #endif
            throw ClassifierError(message: "Apple Intelligence needs macOS 26 or later (and an app built with Xcode 26). Switch the AI engine to Ollama.")
        }
    }
}
