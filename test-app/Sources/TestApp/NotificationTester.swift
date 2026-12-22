import Foundation
import Observation
import UserNotifications

/// Asks for permission and schedules a local test notification.
@MainActor
@Observable
final class NotificationTester: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationTester()

    private(set) var status: String?

    func sendTest(taps: Int) async {
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                status = "Notifications are off for this app. Turn them on in Settings."
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "Test App"
            content.body = "It works. Your count was \(taps)."
            content.sound = .default
            try await center.add(UNNotificationRequest(
                identifier: "test",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
            ))
            status = "Notification coming in 5 seconds."
        } catch {
            status = "Couldn't send: \(error.localizedDescription)"
        }
    }

    /// Without this, iOS hides notifications while the app is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
