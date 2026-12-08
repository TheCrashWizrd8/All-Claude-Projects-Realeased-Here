import SwiftUI

struct UpdateRow: View {
    @EnvironmentObject var m: LevelerModel
    @ObservedObject private var u = Updater.shared
    @State private var confirm = false

    var body: some View {
        HStack {
            Text("Version \(Updater.currentVersion) (build \(Updater.currentBuild))").foregroundStyle(.secondary)
            Spacer()
            switch u.state {
            case .idle, .upToDate, .failed: Button("Check for updates") { u.check() }
            case .checking: ProgressView().controlSize(.small); Text("Checking…")
            case .available: Button("Update to \(u.latest?.version ?? "")") { confirm = true }.buttonStyle(.borderedProminent)
            case .downloading: ProgressView().controlSize(.small); Text("Downloading…")
            case .installing: ProgressView().controlSize(.small); Text("Installing…")
            }
        }
        switch u.state {
        case .upToDate: Text("You're on the latest version.").font(.caption).foregroundStyle(.green)
        case .available: if let n = u.latest?.notes, !n.isEmpty { Text(n).font(.caption).foregroundStyle(.secondary) }
        case .failed(let e): Text(e).font(.caption).foregroundStyle(.red)
        default: EmptyView()
        }
        Color.clear.frame(height: 0).alert("Update Song Leveler?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Update and restart") { u.install { m.stopForUpdate() } }
        } message: { Text("Audio through the leveler stops for a few seconds while the app restarts. Don't do this during a service.") }
    }
}
