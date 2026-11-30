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
    /// Topic words found in the file, e.g. "Mathematics: derivative ×2, integral".
    var evidence: String = ""
}

struct ClassifierError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

protocol SubjectClassifier: Sendable {
    /// Throws a readable error if the model can't be used right now.
    func checkAvailability() async throws
    /// Free-form: the model names the subject and unit itself.
    func classify(_ input: ClassifierInput) async throws -> SubjectInfo
    /// Fixed list: the model must pick one of `options` (your subjects & units).
    /// Returns the picked option and the year.
    func choose(_ input: ClassifierInput, options: [String], descriptions: [String]) async throws -> (choice: String, year: String)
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
        unit: the BROAD unit of the course this belongs to, 1-5 words. A course has only about 4 units \
        a year, so use a wide unit name (e.g. "Algebra", "Cell Biology", "World War II"), never the \
        topic of a single lesson or text. If a unit number is given, include it like "Unit 3 - Genetics". \
        Strongly prefer an existing unit from the list. Write Unknown if you can't tell.
        \(yearRule)
        Decide the subject from WHAT THE CONTENT IS ABOUT, not the kind of document: a report or \
        essay about binary numbers, logic gates or circuits is Engineering or Computer Science, not English.
        Use Title Case and short names that work as folder names. If an existing subject or unit \
        from the lists fits, reuse that exact name instead of inventing a new spelling.
        """
    }

    static func choiceInstructions(_ year: YearMeaning) -> String {
        """
        You file a student's school files. You get a file's name, an excerpt of its contents and a \
        numbered list of options (the student's subjects, or the modules of one subject). Pick the ONE \
        option whose topics best match what the content is about. A worksheet of calculus, algebra, \
        statistics or financial maths is Mathematics even if it mentions physical quantities; it is \
        Engineering only if it is about engineering structures, materials, vehicles, aircraft or \
        telecommunications. Judge by subject matter, not by the type of document: an essay or \
        report about binary, logic gates or circuits belongs with the engineering/technology subject, \
        not English; English is for literature, language, writing about texts and persuasion. \
        Use the topics listed for each unit. Almost everything you are shown is schoolwork: a \
        worksheet, essay, report, notes or exam about any academic topic belongs to one of the \
        options. Pick "\(Course.notSchoolwork)" ONLY for things like receipts, personal photos, \
        installers or forms, or when there is no information at all.
        Also give: \(yearRule(year))
        """
    }

    static func choiceRequest(_ input: ClassifierInput, descriptions: [String]) -> String {
        var lines = ["Options:"]
        lines += descriptions.enumerated().map { "\($0.offset + 1). \($0.element)" }
        lines.append("\(descriptions.count + 1). \(Course.notSchoolwork) (only if it is clearly not schoolwork)")
        lines.append("File name: \(input.fileName)")
        if !input.evidence.isEmpty {
            lines.append("Topic words found in this file (strong evidence; prefer the option they point to unless the content clearly says otherwise): \(input.evidence)")
        }
        if !input.similar.isEmpty {
            lines.append("Similar files the student already filed:\n" + input.similar.map { "- " + $0 }.joined(separator: "\n"))
        }
        lines.append("Contents excerpt:\n\"\"\"\n\(input.excerpt.isEmpty ? "(no readable text)" : input.excerpt)\n\"\"\"")
        return lines.joined(separator: "\n")
    }

    static func yearRule(_ year: YearMeaning) -> String {
        switch year {
        case .calendar:
            return "year: the 4-digit calendar year the work is from, only if clearly stated; otherwise Unknown."
        case .schoolPeriods:
            return "year: always write Unknown."
        case .gradeLevel:
            return "year: the school year or grade level like \"Year 10\", only if clearly stated; otherwise Unknown."
        }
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

    func choose(_ input: ClassifierInput, options: [String], descriptions: [String]) async throws -> (choice: String, year: String) {
        // A schema built at runtime so the model can only answer with one of your options.
        let choiceSchema = DynamicGenerationSchema(name: "Choice", description: "One option from the list",
                                                   anyOf: options + [Course.notSchoolwork])
        let root = DynamicGenerationSchema(name: "Filing", properties: [
            DynamicGenerationSchema.Property(name: "choice", description: "The option that fits best", schema: choiceSchema),
            DynamicGenerationSchema.Property(name: "year", description: "Year as instructed, or Unknown",
                                             schema: DynamicGenerationSchema(type: String.self)),
        ])
        let schema = try GenerationSchema(root: root, dependencies: [])
        let session = LanguageModelSession(instructions: Prompt.choiceInstructions(input.yearMeaning))
        let response = try await session.respond(to: Prompt.choiceRequest(input, descriptions: descriptions),
                                                 schema: schema,
                                                 options: GenerationOptions(temperature: 0))
        let choice = try response.content.value(String.self, forProperty: "choice")
        let year = (try? response.content.value(String.self, forProperty: "year")) ?? ""
        return (choice, year)
    }
}
#endif

// MARK: - Ollama (local server on this Mac)

/// How to talk to a particular local model. Reasoning models (DeepSeek-R1, QwQ, Qwen3) think
/// before answering: they get their recommended settings, room to think, and longer time limits.
struct OllamaProfile {
    let isReasoning: Bool
    let options: [String: Any]
    let timeout: TimeInterval

    init(model: String) {
        let m = model.lowercased()
        isReasoning = m.contains("deepseek-r1") || m.contains("qwq") || m.contains("qwen3") || m.contains("-r1")
        if isReasoning {
            // DeepSeek's guidance for R1: temperature 0.5–0.7 (0.6 recommended), top_p 0.95,
            // no system prompt, and enough context/tokens to finish reasoning.
            // Thinking is capped so a file never takes minutes; if it runs out, we ask again
            // without thinking (see OllamaClassifier.generate).
            options = ["temperature": 0.6, "top_p": 0.95, "num_ctx": 8192, "num_predict": 2048]
            timeout = 300
        } else {
            options = ["temperature": 0, "num_ctx": 4096]
            timeout = 180
        }
    }
}

struct OllamaClassifier: SubjectClassifier {
    let model: String
    private let base = URL(string: "http://127.0.0.1:11434")!
    var profile: OllamaProfile { OllamaProfile(model: model) }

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
        let data = try await generate(system: Prompt.instructions(input.yearMeaning), prompt: Prompt.request(input), schema: schema)
        return try JSONDecoder().decode(SubjectInfo.self, from: data)
    }

    func choose(_ input: ClassifierInput, options: [String], descriptions: [String]) async throws -> (choice: String, year: String) {
        let schema: [String: Any] = [
            "type": "object",
            "properties": ["choice": ["type": "string", "enum": options + [Course.notSchoolwork]],
                           "year": ["type": "string"]],
            "required": ["choice", "year"],
        ]
        var prompt = Prompt.choiceRequest(input, descriptions: descriptions)
        if profile.isReasoning {
            prompt += "\n\nThink it through briefly, then answer with JSON: {\"choice\": <exactly one option text>, \"year\": <year or Unknown>}."
        }
        let data = try await generate(system: Prompt.choiceInstructions(input.yearMeaning), prompt: prompt, schema: schema)
        struct Answer: Decodable { let choice: String; let year: String? }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        return (answer.choice, answer.year ?? "")
    }

    /// Sends one request and returns the model's JSON answer (with any reasoning removed).
    /// Reasoning models first get to think; if that times out or gives no usable answer,
    /// they're asked once more to answer straight away.
    private func generate(system: String, prompt: String, schema: [String: Any]) async throws -> Data {
        let profile = self.profile
        guard profile.isReasoning else {
            return try await send(["system": system, "prompt": prompt], options: profile.options,
                                  schema: schema, timeout: profile.timeout)
        }
        // R1 works best with everything in the user message and its thinking kept separate.
        let full = system + "\n\n" + prompt
        do {
            return try await send(["prompt": full, "think": true], options: profile.options,
                                  schema: schema, timeout: profile.timeout)
        } catch {
            var quick = profile.options
            quick["num_predict"] = 300
            return try await send(["prompt": full, "think": false], options: quick, schema: schema, timeout: 120)
        }
    }

    private func send(_ fields: [String: Any], options: [String: Any], schema: [String: Any],
                      timeout: TimeInterval) async throws -> Data {
        var body: [String: Any] = ["model": model, "format": schema, "stream": false, "options": options]
        body.merge(fields) { $1 }
        var request = URLRequest(url: base.appendingPathComponent("api/generate"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = timeout

        let (data, _) = try await URLSession.shared.data(for: request)
        struct Reply: Decodable { let response: String?; let error: String? }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        if let error = reply.error { throw ClassifierError(message: "Ollama: \(error)") }
        guard let text = reply.response, let json = Self.extractJSON(text) else {
            throw ClassifierError(message: "The model didn't give a usable answer.")
        }
        return json
    }

    /// Pulls the JSON object out of a reply, skipping any <think>…</think> reasoning.
    static func extractJSON(_ text: String) -> Data? {
        var t = text
        if let end = t.range(of: "</think>") { t = String(t[end.upperBound...]) }
        guard let open = t.firstIndex(of: "{"), let close = t.lastIndex(of: "}"), open < close else { return nil }
        return String(t[open...close]).data(using: .utf8)
    }
}

/// Only one AI request at a time across all windows: the on-device models don't like
/// being asked several things at once, and a queue is just as fast overall.
actor AIGate {
    static let shared = AIGate()
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
    }
}

struct QueuedClassifier: SubjectClassifier {
    let inner: any SubjectClassifier

    func checkAvailability() async throws { try await inner.checkAvailability() }

    func classify(_ input: ClassifierInput) async throws -> SubjectInfo {
        await AIGate.shared.acquire()
        do { let r = try await inner.classify(input); await AIGate.shared.release(); return r }
        catch { await AIGate.shared.release(); throw error }
    }

    func choose(_ input: ClassifierInput, options: [String], descriptions: [String]) async throws -> (choice: String, year: String) {
        await AIGate.shared.acquire()
        do { let r = try await inner.choose(input, options: options, descriptions: descriptions); await AIGate.shared.release(); return r }
        catch { await AIGate.shared.release(); throw error }
    }
}

// MARK: - Factory

enum Classifiers {
    static func make(_ engine: AIEngine, ollamaModel: String) throws -> any SubjectClassifier {
        switch engine {
        case .ollama:
            return QueuedClassifier(inner: OllamaClassifier(model: ollamaModel.trimmingCharacters(in: .whitespaces)))
        case .apple:
            #if canImport(FoundationModels)
            if #available(macOS 26.0, *) { return QueuedClassifier(inner: AppleClassifier()) }
            #endif
            throw ClassifierError(message: "Apple Intelligence needs macOS 26 or later (and an app built with Xcode 26). Switch the AI engine to Ollama.")
        }
    }
}
