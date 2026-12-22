import Foundation
import Observation
import TestAppShared
import WidgetKit

struct TestResult: Codable {
    var passed: Bool
    var note: String
    var date: Date
}

/// Remembers which tests passed, and tells the widget when that changes.
@MainActor
@Observable
final class TestResults {
    static let shared = TestResults()

    private(set) var results: [String: TestResult]
    private(set) var running: Set<String> = []

    private static let key = "testResults"

    private init() {
        results = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([String: TestResult].self, from: $0) } ?? [:]
    }

    var passed: Int { TestCatalog.all.count { results[$0.id]?.passed == true } }
    var failed: Int { TestCatalog.all.count { results[$0.id]?.passed == false } }

    func record(_ id: String, passed: Bool, note: String) {
        results[id] = TestResult(passed: passed, note: note, date: .now)
        save()
    }

    func clear() {
        results = [:]
        save()
    }

    func run(_ test: TestCase) async {
        guard case .automatic(let check) = test.kind, !running.contains(test.id) else { return }
        running.insert(test.id)
        defer { running.remove(test.id) }
        do {
            record(test.id, passed: true, note: try await check())
        } catch {
            record(test.id, passed: false, note: error.localizedDescription)
        }
    }

    func runAutomatic() async {
        await withTaskGroup(of: Void.self) { group in
            for test in TestCatalog.all where test.isAutomatic {
                group.addTask { await self.run(test) }
            }
        }
    }

    /// A plain-text list to share.
    var report: String {
        let lines = TestCatalog.sections.map { section in
            let tests = section.tests.map { test in
                let result = results[test.id]
                let mark = result.map { $0.passed ? "PASS" : "FAIL" } ?? "NOT TESTED"
                let note = result.map { $0.note.isEmpty ? "" : " (\($0.note))" } ?? ""
                return "  \(mark): \(test.title)\(note)"
            }
            return ([section.title] + tests).joined(separator: "\n")
        }
        return "Test App: \(passed) passed, \(failed) failed, \(TestCatalog.all.count) in total\n\n"
            + lines.joined(separator: "\n\n")
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(results), forKey: Self.key)
        TestSummary(passed: passed, failed: failed, total: TestCatalog.all.count).save()
        WidgetCenter.shared.reloadTimelines(ofKind: "ResultsWidget")
    }
}

/// A test that failed, with a reason people can read.
struct TestFailure: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

func require(_ condition: Bool, _ reason: String) throws {
    if !condition { throw TestFailure(reason) }
}
