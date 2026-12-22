import Foundation

/// Data shared with Test App. Keep the group and key names the same as in
/// test-app/Sources/TestAppShared/SharedStore.swift.
public enum SharedStore {
    /// xtool adds a prefix to bundle and group IDs when it signs an app, so the
    /// real group ID has to be worked out while running.
    public static var groupID: String {
        let base = "com.example.testsuite"
        let prefix = Bundle.main.bundleIdentifier?.split(separator: ".").first.map(String.init) ?? ""
        return prefix.hasPrefix("XTL-") ? "group.\(prefix).\(base)" : "group.\(base)"
    }

    public static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    public static var defaults: UserDefaults {
        folder == nil ? .standard : UserDefaults(suiteName: groupID) ?? .standard
    }

    public enum Key {
        public static let sharedCount = "sharedCount"
        public static let noteFromBuddy = "noteFromBuddy"
        public static let noteFromTestApp = "noteFromTestApp"
        public static let received = "received"
    }

    /// Things sent from the share sheet, newest first.
    public static var received: [String] {
        get { defaults.stringArray(forKey: Key.received) ?? [] }
        set { defaults.set(Array(newValue.prefix(20)), forKey: Key.received) }
    }
}
