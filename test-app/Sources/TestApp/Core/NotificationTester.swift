import Foundation
import Observation
import UserNotifications

/// Asks for permission and schedules local test notifications.
@MainActor
@Observable
final class NotificationTester: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationTester()

    private(set) var status: String?

    func sendTest() async {
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound, .badge]) else {
                status = "Notifications are off for this app. Turn them on in Settings."
                return
            }
            center.setNotificationCategories([
                UNNotificationCategory(identifier: "test", actions: [
                    UNNotificationAction(identifier: "yes", title: "It works"),
                    UNTextInputNotificationAction(
                        identifier: "reply", title: "Reply",
                        textInputButtonTitle: "Send", textInputPlaceholder: "Say something"
                    ),
                ], intentIdentifiers: []),
            ])
            let content = UNMutableNotificationContent()
            content.title = "Test App"
            content.body = "Touch and hold this to see its buttons."
            content.sound = .default
            content.badge = 1
            content.categoryIdentifier = "test"
            try await center.add(UNNotificationRequest(
                identifier: "test",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
            ))
            status = "Coming in 5 seconds."
        } catch {
            status = "Couldn't send: \(error.localizedDescription)"
        }
    }

    func clearBadge() async {
        try? await UNUserNotificationCenter.current().setBadgeCount(0)
        status = "Badge cleared."
    }

    // These use callbacks, not async. The async versions finish on a background
    // thread, and UIKit crashes the app when a notification button is tapped.

    /// Without this, iOS hides notifications while the app is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let answer = (response as? UNTextInputNotificationResponse).map { "You replied: \($0.userText)" }
            ?? (response.actionIdentifier == "yes" ? "You tapped It works" : "You opened it")
        DispatchQueue.main.async {
            self.status = answer
            TestResults.shared.record("notifications", passed: true, note: answer)
            completionHandler()
        }
    }
}
