import Foundation

/// Data that Test App, its widgets and Test Buddy can all read.
public enum SharedStore {
    /// xtool adds a prefix to bundle and group IDs when it signs an app, so the
    /// real group ID has to be worked out while running.
    public static var groupID: String {
        let base = "com.example.testsuite"
        let prefix = Bundle.main.bundleIdentifier?.split(separator: ".").first.map(String.init) ?? ""
        return prefix.hasPrefix("XTL-") ? "group.\(prefix).\(base)" : "group.\(base)"
    }

    /// The shared folder, or nil if the app wasn't signed with the group.
    public static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    /// Shared settings. Falls back to the app's own when the group is missing.
    public static var defaults: UserDefaults {
        folder == nil ? .standard : UserDefaults(suiteName: groupID) ?? .standard
    }

    public enum Key {
        public static let summary = "summary"
        public static let sharedCount = "sharedCount"
        public static let noteFromBuddy = "noteFromBuddy"
        public static let noteFromTestApp = "noteFromTestApp"
    }
}

/// How the tests are going, for the widget.
public struct TestSummary: Codable, Sendable {
    public var passed: Int
    public var failed: Int
    public var total: Int

    public init(passed: Int, failed: Int, total: Int) {
        self.passed = passed
        self.failed = failed
        self.total = total
    }

    public static func load() -> TestSummary? {
        SharedStore.defaults.data(forKey: SharedStore.Key.summary)
            .flatMap { try? JSONDecoder().decode(TestSummary.self, from: $0) }
    }

    public func save() {
        SharedStore.defaults.set(try? JSONEncoder().encode(self), forKey: SharedStore.Key.summary)
    }
}
