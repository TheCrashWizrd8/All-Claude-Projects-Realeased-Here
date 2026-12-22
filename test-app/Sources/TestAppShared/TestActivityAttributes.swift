import ActivityKit
import Foundation

/// Describes the Live Activity. The app and the widget extension both use it.
public struct TestActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var taps: Int

        public init(taps: Int) {
            self.taps = taps
        }
    }

    public var startDate: Date
    public var endDate: Date

    public init(startDate: Date, endDate: Date) {
        self.startDate = startDate
        self.endDate = endDate
    }
}
