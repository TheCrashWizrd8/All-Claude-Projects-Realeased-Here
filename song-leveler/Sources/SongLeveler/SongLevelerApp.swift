import SwiftUI
import LevelerCore

@main
struct SongLevelerApp: App {
    @StateObject private var model = LevelerModel()
    var body: some Scene {
        WindowGroup("Song Leveler") { MainView().environmentObject(model).frame(minWidth: 560, minHeight: 520) }
        MenuBarExtra { MenuBarView().environmentObject(model) } label: {
            Image(systemName: "waveform.circle.fill").foregroundStyle(model.statusColor)
        }
        Settings { SettingsView().environmentObject(model) }
    }
}
