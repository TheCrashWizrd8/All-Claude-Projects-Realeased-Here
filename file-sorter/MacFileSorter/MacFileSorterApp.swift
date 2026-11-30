import SwiftUI

@main
struct MacFileSorterApp: App {
    @StateObject private var model = SorterModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 780, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 940, height: 640)
    }
}
