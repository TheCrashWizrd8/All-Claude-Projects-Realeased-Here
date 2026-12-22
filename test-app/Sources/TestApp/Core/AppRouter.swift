import Foundation
import Observation

/// Handles links and Home Screen shortcuts, and holds state used across pages.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    var isNotchOpen = false
    private(set) var lastReply: String?

    /// testapp://tap?count=5, testapp://run and testapp://reply?message=Hi
    func open(_ url: URL) {
        guard url.scheme == "testapp" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        switch url.host() {
        case "tap":
            addTaps(value("count").flatMap(Int.init) ?? 1)
        case "run":
            runChecks()
        case "reply":
            let message = String((value("message") ?? "").prefix(200))
            lastReply = message
            TestResults.shared.record("buddy-link", passed: true, note: "Test Buddy replied: \(message)")
        default:
            break
        }
    }

    func perform(shortcut: String) {
        TestResults.shared.record("quick-actions", passed: true, note: "Opened from the Home Screen icon")
        if shortcut == "tap" { addTaps(1) } else { runChecks() }
    }

    private func addTaps(_ count: Int) {
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: "tapCount") + min(max(count, 1), 100), forKey: "tapCount")
        TestResults.shared.record("links", passed: true, note: "A link opened the app")
    }

    private func runChecks() {
        Task { await TestResults.shared.runAutomatic() }
    }
}
