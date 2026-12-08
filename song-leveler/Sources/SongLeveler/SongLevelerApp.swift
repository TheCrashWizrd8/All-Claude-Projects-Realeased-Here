import SwiftUI
import LevelerCore

@main
struct SongLevelerApp: App {
    @StateObject private var model = LevelerModel()
    var body: some Scene {
        WindowGroup("Song Leveler") { MainView().environmentObject(model).frame(minWidth: 560, minHeight: 520).onAppear { Snapshot.run(model: model) } }
        MenuBarExtra { MenuBarView().environmentObject(model) } label: {
            Image(nsImage: model.menuIcon)
        }
        Settings { SettingsView().environmentObject(model) }
    }
}
