import SwiftUI
import TestBuddyShared

@main
struct TestBuddyApp: App {
    var body: some Scene {
        WindowGroup {
            BuddyView()
        }
    }
}

/// The other half of Test App's app-to-app tests.
struct BuddyView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var message: String?
    @State private var reply = "Got it, thanks!"
    @State private var count = 0
    @State private var note = ""
    @State private var fromTestApp = ""
    @State private var received: [String] = []
    @State private var pasted = ""
    @State private var problem = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Messages") {
                    LabeledContent("From Test App", value: message ?? "None yet")
                    TextField("Reply", text: $reply)
                    Button("Send reply", systemImage: "paperplane") { Task { await sendReply() } }
                    if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
                }
                Section("Shared data") {
                    Stepper("Shared count: \(count)", value: $count)
                    LabeledContent("Note from Test App", value: fromTestApp.isEmpty ? "None" : fromTestApp)
                    TextField("Note for Test App", text: $note)
                    if SharedStore.folder == nil {
                        Text("The shared folder is missing, so this can't work.").foregroundStyle(.red)
                    }
                }
                Section("From the share sheet") {
                    if received.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                    ForEach(Array(received.enumerated()), id: \.offset) { Text($0.element) }
                    if !received.isEmpty {
                        Button("Clear", role: .destructive) {
                            SharedStore.received = []
                            received = []
                        }
                    }
                }
                Section("Clipboard") {
                    PasteButton(payloadType: String.self) { pasted = $0.first ?? "" }
                    if !pasted.isEmpty { Text(pasted) }
                    Button("Copy a line for Test App", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = "Copied from Test Buddy"
                    }
                }
            }
            .navigationTitle("Test Buddy")
        }
        .tint(.purple)
        .onOpenURL { url in
            guard url.host() == "hello" else { return }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            message = (items?.first { $0.name == "message" }?.value).map { String($0.prefix(200)) }
        }
        .onChange(of: count) { _, count in SharedStore.defaults.set(count, forKey: SharedStore.Key.sharedCount) }
        .onChange(of: note) { _, note in SharedStore.defaults.set(note, forKey: SharedStore.Key.noteFromBuddy) }
        .onChange(of: scenePhase, initial: true) { _, phase in if phase == .active { load() } }
    }

    private func load() {
        count = SharedStore.defaults.integer(forKey: SharedStore.Key.sharedCount)
        note = SharedStore.defaults.string(forKey: SharedStore.Key.noteFromBuddy) ?? ""
        fromTestApp = SharedStore.defaults.string(forKey: SharedStore.Key.noteFromTestApp) ?? ""
        received = SharedStore.received
    }

    private func sendReply() async {
        var link = URLComponents(string: "testapp://reply")!
        link.queryItems = [URLQueryItem(name: "message", value: reply)]
        problem = await UIApplication.shared.open(link.url!) ? "" : "Test App isn't installed."
    }
}
