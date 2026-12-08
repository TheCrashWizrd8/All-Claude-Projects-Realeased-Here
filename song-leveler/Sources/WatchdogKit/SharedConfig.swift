import Foundation

/// Settings the leveler app and the failover watchdog share, so the operator edits them once (in the app's Settings)
/// and the watchdog uses the same values. Backed by one UserDefaults suite both processes open.
public enum SharedConfig {
    public static let defaults = UserDefaults(suiteName: "com.songleveler.shared") ?? .standard

    public static func string(_ key: String, _ fallback: String) -> String { defaults.string(forKey: key) ?? fallback }

    /// "3,4" -> [3, 4]. Accepts commas, spaces, dashes and "and"; nil unless exactly two different M32 input channels (1-32).
    public static func channelPair(_ text: String) -> [Int]? {
        let nums = text.lowercased().split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard nums.count == 2, nums[0] != nums[1], nums.allSatisfy({ (1...32).contains($0) }) else { return nil }
        return nums
    }

    public static func isValidIPv4(_ s: String) -> Bool {
        var addr = in_addr()
        return inet_pton(AF_INET, s.trimmingCharacters(in: .whitespaces), &addr) == 1
    }

    /// Why failover must NOT be armed with these values, or nil if they are usable.
    /// A wrong channel here would mute the wrong desk channels, so this is strict.
    public static func validate(ip: String, main: String, backup: String) -> String? {
        if !isValidIPv4(ip) { return "The M32's IP address isn't valid (it should look like 192.168.1.50)." }
        guard let m = channelPair(main) else { return "Leveled channels must be two different M32 channels from 1 to 32, for example 3,4." }
        guard let b = channelPair(backup) else { return "Backup channels must be two different M32 channels from 1 to 32, for example 5,6." }
        if !Set(m).isDisjoint(with: Set(b)) { return "The leveled and backup channels must be different channels." }
        return nil
    }
}
