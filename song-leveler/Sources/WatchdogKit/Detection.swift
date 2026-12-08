import Foundation

public enum FailureReason: Int, CustomStringConvertible {
    case none = 0, heartbeatStopped = 1, silentFeed = 2, appReportedError = 3
    public var description: String {
        switch self {
        case .none: return "none"; case .heartbeatStopped: return "heartbeat stopped"
        case .silentFeed: return "feed went silent"; case .appReportedError: return "app reported an error"
        }
    }
}

/// Detection 1 + 3: heartbeat counter and the app's own error code. Pure logic, clock injected.
/// Arms only after it has seen the counter move, so a not-yet-started app doesn't trigger failover.
public struct HeartbeatDetector {
    public var stallLimit: Double = 0.020          // 20 ms with no progress = failure
    private var lastCounter: UInt64 = 0
    private var lastChange: Double = 0
    public private(set) var armed = false

    public init() {}

    /// error: 0 ok, 100 stopped on purpose (disarms), anything else is an error report.
    public mutating func update(counter: UInt64, error: UInt64, now: Double) -> FailureReason {
        if error == 100 { armed = false; lastCounter = counter; lastChange = now; return .none }
        if counter != lastCounter { lastCounter = counter; lastChange = now; armed = true }
        guard armed else { return .none }
        if error != 0 { return .appReportedError }
        return now - lastChange >= stallLimit ? .heartbeatStopped : .none
    }

    public mutating func disarm(now: Double, counter: UInt64) { armed = false; lastCounter = counter; lastChange = now }
}

/// Detection 2: backup pair has signal while the main pair is silent. Levels are linear (1.0 = 0 dBFS).
public struct SilentFeedDetector {
    public var backupThreshold: Float = 0.00316     // -50 dBFS
    public var mainSilence: Float = 0.0001          // -80 dBFS
    public var holdTime: Double = 0.150
    private var since: Double?

    public init() {}

    public mutating func update(mainLevel: Float, backupLevel: Float, now: Double) -> FailureReason {
        if backupLevel > backupThreshold && mainLevel < mainSilence {
            if since == nil { since = now }
            return now - since! >= holdTime ? .silentFeed : .none
        }
        since = nil
        return .none
    }
}
