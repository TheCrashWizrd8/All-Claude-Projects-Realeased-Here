import SwiftUI

@main
struct MacFileSorterApp: App {
    @StateObject private var model = SorterModel()

    init() {
        // Always open a fresh main window. Restoring old window state could bring the
        // app back with no window if it was closed while a sheet (e.g. Options) was open.
        UserDefaults.standard.register(defaults: ["NSQuitAlwaysKeepsWindows": false])
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 720)
        .handlesExternalEvents(matching: ["*"])
    }
}
