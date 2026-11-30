import SwiftUI

struct UpdateSheet: View {
    @ObservedObject var updater = Updater.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.app.fill").font(.system(size: 34)).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.bold())
                    Text("You have version \(Updater.currentVersion)").foregroundStyle(.secondary)
                }
            }
            switch updater.state {
            case .checking:
                ProgressView("Checking GitHub…")
            case .available:
                if let latest = updater.latest {
                    Text("Version \(latest.version) is ready.").font(.headline)
                    if !latest.notes.isEmpty {
                        Text(latest.notes).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("Your settings, subjects, school years, what it has learned and the labels on your files are all kept. The app restarts when it's done.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .downloading:
                ProgressView("Downloading…")
            case .installing:
                ProgressView("Installing and restarting…")
            case .upToDate:
                Text("You're on the latest version.")
            case .failed(let error):
                Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            case .idle:
                EmptyView()
            }
            HStack {
                Spacer()
                Button(updater.state == .available ? "Later" : "Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(updater.state == .downloading || updater.state == .installing)
                if updater.state == .available {
                    Button("Update Now") { updater.install() }.keyboardShortcut(.defaultAction)
                } else if case .failed = updater.state {
                    Button("Try Again") { updater.check(userInitiated: true) }
                }
            }
        }
        .padding(22)
        .frame(width: 440)
    }

    private var title: String {
        switch updater.state {
        case .available: return "Update available"
        case .upToDate: return "Up to date"
        default: return "Software Update"
        }
    }
}
