import SwiftUI
import UserNotifications

@main
struct TestAppApp: App {
    init() {
        UNUserNotificationCenter.current().delegate = NotificationTester.shared
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
