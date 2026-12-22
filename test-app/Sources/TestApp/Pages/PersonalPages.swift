import ContactsUI
import EventKit
import EventKitUI
import HealthKit
import LocalAuthentication
import SwiftUI

struct FaceIDPage: View {
    @State private var isUnlocked = false
    @State private var message = ""

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: isUnlocked ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 80))
                .foregroundStyle(isUnlocked ? .green : .secondary)
                .contentTransition(.symbolEffect(.replace))
            Text(isUnlocked ? "Unlocked" : "Locked").font(.title2.bold())
            Text(message).foregroundStyle(.secondary)
            Button(isUnlocked ? "Lock again" : "Unlock") {
                if isUnlocked { isUnlocked = false } else { Task { await unlock() } }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding()
    }

    private func unlock() async {
        do {
            isUnlocked = try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Test unlocking")
            message = ""
        } catch {
            message = error.localizedDescription
        }
    }
}

struct ContactPage: View {
    @State private var name: String?
    @State private var isOpen = false

    var body: some View {
        VStack(spacing: 20) {
            ContentUnavailableView(name ?? "Nobody picked", systemImage: "person.crop.circle")
            Button("Pick a contact") { isOpen = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding()
        .background { ContactPicker(isOpen: $isOpen, name: $name) }
    }

    /// The contact picker must be presented by UIKit. It shows up blank in a sheet.
    private struct ContactPicker: UIViewControllerRepresentable {
        @Binding var isOpen: Bool
        @Binding var name: String?

        func makeCoordinator() -> Coordinator { Coordinator(self) }
        func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

        func updateUIViewController(_ controller: UIViewController, context: Context) {
            context.coordinator.parent = self
            guard isOpen, controller.presentedViewController == nil else { return }
            let picker = CNContactPickerViewController()
            picker.delegate = context.coordinator
            DispatchQueue.main.async {
                controller.present(picker, animated: true)
                isOpen = false
            }
        }

        final class Coordinator: NSObject, CNContactPickerDelegate {
            var parent: ContactPicker
            init(_ parent: ContactPicker) { self.parent = parent }

            func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
                parent.name = CNContactFormatter.string(from: contact, style: .fullName) ?? "No name"
            }
        }
    }
}

struct CalendarPage: View {
    @State private var isOpen = false
    @State private var message = "Nothing added yet"

    var body: some View {
        VStack(spacing: 20) {
            ContentUnavailableView(message, systemImage: "calendar")
            Button("Add a test event") { isOpen = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding()
        .sheet(isPresented: $isOpen) {
            EventEditor(message: $message).ignoresSafeArea()
        }
    }

    private struct EventEditor: UIViewControllerRepresentable {
        @Binding var message: String
        @Environment(\.dismiss) private var dismiss

        func makeCoordinator() -> Coordinator { Coordinator(self) }

        func makeUIViewController(context: Context) -> EKEventEditViewController {
            let store = EKEventStore()
            let event = EKEvent(eventStore: store)
            event.title = "Test App event"
            event.startDate = .now.addingTimeInterval(3600)
            event.endDate = .now.addingTimeInterval(7200)
            let editor = EKEventEditViewController()
            editor.eventStore = store
            editor.event = event
            editor.editViewDelegate = context.coordinator
            return editor
        }

        func updateUIViewController(_ editor: EKEventEditViewController, context: Context) {}

        final class Coordinator: NSObject, EKEventEditViewDelegate {
            let parent: EventEditor
            init(_ parent: EventEditor) { self.parent = parent }

            func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
                parent.message = action == .saved ? "Event added" : "Cancelled"
                parent.dismiss()
            }
        }
    }
}

struct RemindersPage: View {
    @State private var message = "Not started"

    var body: some View {
        VStack(spacing: 20) {
            ContentUnavailableView(message, systemImage: "checklist")
            Button("Test Reminders") { Task { await test() } }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding()
    }

    private func test() async {
        let store = EKEventStore()
        do {
            guard try await store.requestFullAccessToReminders() else {
                message = "Reminders is off for this app. Turn it on in Settings."
                return
            }
            let reminder = EKReminder(eventStore: store)
            reminder.title = "Test App reminder"
            reminder.calendar = store.defaultCalendarForNewReminders()
            try store.save(reminder, commit: true)
            let found = store.calendarItem(withIdentifier: reminder.calendarItemIdentifier) != nil
            try store.remove(reminder, commit: true)
            message = found ? "Added, found and deleted a reminder" : "Couldn't find the new reminder"
        } catch {
            message = error.localizedDescription
        }
    }
}

struct HealthPage: View {
    @State private var message = "Not started"

    var body: some View {
        VStack(spacing: 20) {
            ContentUnavailableView(message, systemImage: "heart")
            Button("Show today's steps") { Task { await load() } }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!HKHealthStore.isHealthDataAvailable())
        }
        .padding()
    }

    private func load() async {
        let store = HKHealthStore()
        let steps = HKQuantityType(.stepCount)
        do {
            try await store.requestAuthorization(toShare: [], read: [steps])
            let today = HKQuery.predicateForSamples(withStart: Calendar.current.startOfDay(for: .now), end: nil)
            let query = HKStatisticsQueryDescriptor(
                predicate: .quantitySample(type: steps, predicate: today),
                options: .cumulativeSum
            )
            let total = try await query.result(for: store)?.sumQuantity()?.doubleValue(for: .count())
            // iOS doesn't tell apps when reading was refused, only that there's nothing.
            message = total.map { "\(Int($0).formatted()) steps today" } ?? "No steps, or access is off"
        } catch {
            message = error.localizedDescription
        }
    }
}
