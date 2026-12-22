import CoreSpotlight
import SwiftUI
import UniformTypeIdentifiers

struct NotificationsPage: View {
    @State private var tester = NotificationTester.shared

    var body: some View {
        VStack(spacing: 16) {
            ContentUnavailableView(tester.status ?? "Nothing sent yet", systemImage: "bell")
            Button("Notify me in 5 seconds") { Task { await tester.sendTest() } }
                .buttonStyle(.borderedProminent)
            Button("Clear the icon badge") { Task { await tester.clearBadge() } }
                .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .padding()
    }
}

struct LiveActivityPage: View {
    @AppStorage("tapCount") private var tapCount = 0
    @Environment(\.scenePhase) private var scenePhase
    @State private var activity = LiveActivityController()

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Text("\(tapCount)").font(.system(size: 90, weight: .bold, design: .rounded)).monospacedDigit()
            if let message = activity.errorMessage { Text(message).foregroundStyle(.red) }
            Spacer()
            Button("Add a tap") { tapCount += 1 }
                .buttonStyle(.bordered)
            Button(activity.isRunning ? "Stop Live Activity" : "Start Live Activity") {
                if activity.isRunning {
                    Task { await activity.stop() }
                } else {
                    activity.start(taps: tapCount)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
        .padding()
        .onChange(of: tapCount) { _, taps in Task { await activity.update(taps: taps) } }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { activity.refresh() }
        }
    }
}

struct WidgetsPage: View {
    @State private var results = TestResults.shared

    var body: some View {
        VStack(spacing: 12) {
            Text("\(results.passed)").font(.system(size: 90, weight: .bold, design: .rounded))
            Text("tests passed").foregroundStyle(.secondary)
            Text("Touch and hold the Home Screen, tap Edit, then Add Widget, and search for Test App. There are Lock Screen versions too.")
                .multilineTextAlignment(.center)
                .padding(.top)
        }
        .padding()
    }
}

struct IconsPage: View {
    @State private var current = UIApplication.shared.alternateIconName
    @State private var message = ""

    private let icons: [(name: String?, title: String, file: String)] = [
        (nil, "Sunset", "AppIcon"),
        ("Ocean", "Ocean", "Icon-Ocean"),
        ("Forest", "Forest", "Icon-Forest"),
        ("Mono", "Mono", "Icon-Mono"),
        ("Paper", "Paper", "Icon-Paper"),
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 20)], spacing: 24) {
                ForEach(icons, id: \.title) { icon in
                    Button { Task { await choose(icon.name) } } label: {
                        VStack(spacing: 8) {
                            Image(uiImage: UIImage(named: icon.file) ?? UIImage())
                                .resizable()
                                .frame(width: 88, height: 88)
                                .clipShape(.rect(cornerRadius: 20))
                                .padding(5)
                                .overlay {
                                    if current == icon.name {
                                        RoundedRectangle(cornerRadius: 25).stroke(.tint, lineWidth: 3)
                                    }
                                }
                            Text(icon.title).font(.subheadline)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(current == icon.name ? .isSelected : [])
                }
            }
            .padding()
            Text(message).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func choose(_ name: String?) async {
        do {
            try await UIApplication.shared.setAlternateIconName(name)
            current = name
            message = ""
        } catch {
            message = "Couldn't change it: \(error.localizedDescription)"
        }
    }
}

struct QuickActionsPage: View {
    @AppStorage("tapCount") private var tapCount = 0

    var body: some View {
        ContentUnavailableView("\(tapCount) taps", systemImage: "hand.tap", description: Text("This should go up by one, and the test passes by itself."))
    }
}

struct NotchPage: View {
    @State private var router = AppRouter.shared

    var body: some View {
        VStack(spacing: 16) {
            Button(router.isNotchOpen ? "Close notch panel" : "Open notch panel") { router.isNotchOpen.toggle() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Text("Apps can only draw around a notch while they're open.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .onDisappear { router.isNotchOpen = false }
    }
}

struct SearchPage: View {
    @State private var message = "Not added"

    var body: some View {
        VStack(spacing: 16) {
            ContentUnavailableView(message, systemImage: "magnifyingglass")
            Button("Add to iPhone search") { Task { await add() } }
                .buttonStyle(.borderedProminent)
            Button("Remove it") { Task { await remove() } }
                .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .padding()
    }

    private func add() async {
        let details = CSSearchableItemAttributeSet(contentType: .text)
        details.title = "Zebra Lighthouse"
        details.contentDescription = "Added by Test App"
        let item = CSSearchableItem(uniqueIdentifier: "zebra", domainIdentifier: "test", attributeSet: details)
        do {
            try await CSSearchableIndex.default().indexSearchableItems([item])
            message = "Added. Swipe down on the Home Screen and search for Zebra Lighthouse."
        } catch {
            message = error.localizedDescription
        }
    }

    private func remove() async {
        do {
            try await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: ["test"])
            message = "Removed"
        } catch {
            message = error.localizedDescription
        }
    }
}
