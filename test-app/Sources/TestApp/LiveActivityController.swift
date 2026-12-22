import ActivityKit
import Foundation
import Observation
import TestAppShared

/// Starts, updates and ends the test Live Activity.
@MainActor
@Observable
final class LiveActivityController {
    private(set) var isRunning = false
    private(set) var errorMessage: String?

    private static let duration: TimeInterval = 5 * 60

    /// Matches the button to what is really on the Lock Screen.
    func refresh() {
        isRunning = !Activity<TestActivityAttributes>.activities.isEmpty
    }

    func start(taps: Int) {
        errorMessage = nil
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            errorMessage = "Live Activities are off for this app. Turn them on in Settings."
            return
        }
        let now = Date.now
        let end = now.addingTimeInterval(Self.duration)
        do {
            _ = try Activity.request(
                attributes: TestActivityAttributes(startDate: now, endDate: end),
                content: ActivityContent(state: .init(taps: taps), staleDate: end)
            )
            isRunning = true
        } catch {
            errorMessage = "Couldn't start: \(error.localizedDescription)"
        }
    }

    func update(taps: Int) async {
        for activity in Activity<TestActivityAttributes>.activities {
            await activity.update(
                ActivityContent(state: .init(taps: taps), staleDate: activity.attributes.endDate)
            )
        }
    }

    func stop() async {
        for activity in Activity<TestActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        isRunning = false
    }
}
