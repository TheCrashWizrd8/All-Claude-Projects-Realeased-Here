import SwiftUI
import AppKit

/// Lists identical copies, probable older versions and clutter in the folder being sorted.
struct DuplicatesSheet: View {
    @EnvironmentObject private var model: SorterModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let report = model.duplicatesInScope
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Duplicates & clutter in “\(model.scopeName)”").font(.headline)
                Spacer()
                if model.isFindingDuplicates { ProgressView().controlSize(.small) }
            }
            if report.isEmpty {
                Text(model.isFindingDuplicates ? "Checking files…" : "No duplicates or clutter found here.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                List {
                    if !report.identical.isEmpty {
                        Section {
                            ForEach(report.identical) { GroupRows(group: $0) }
                        } header: {
                            sectionHeader("Identical copies", "Exactly the same contents. The one marked Keep stays where it is.")
                        }
                    }
                    if !report.versions.isEmpty {
                        Section {
                            ForEach(report.versions) { GroupRows(group: $0) }
                        } header: {
                            sectionHeader("Probably versions of the same file",
                                          "Same name apart from “copy”, “(1)”, “v2”, “final” and so on. Keep marks the newest. These are only flagged, never moved automatically.")
                        }
                    }
                    if !report.clutter.isEmpty {
                        Section {
                            ForEach(report.clutter) { item in
                                if let f = model.file(item.fileID) {
                                    FileLine(file: f, note: item.reason, keep: false)
                                }
                            }
                        } header: {
                            HStack(alignment: .bottom) {
                                sectionHeader("Clutter", "Empty files, leftover Office lock files and unfinished downloads.")
                                Spacer()
                                Button("Move All to Trash") { model.moveToTrash(report.clutter.map(\.fileID)) }
                            }
                        }
                    }
                }
                .frame(minHeight: 340)
            }
            Toggle("When sorting, put identical copies in a “Duplicates” folder", isOn: $model.setAsideDuplicates)
            HStack {
                let extras = report.identical.flatMap(\.extras)
                Button("Set Aside \(extras.count) Identical Cop\(extras.count == 1 ? "y" : "ies") Now") {
                    model.setAside(extras)
                    dismiss()
                }
                .disabled(extras.isEmpty || model.isWorking)
                .help("Moves them into a “Duplicates” folder here. You can undo this.")
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620)
    }

    private func sectionHeader(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.bold())
            Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct GroupRows: View {
    let group: DuplicateReport.Group
    @EnvironmentObject private var model: SorterModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(group.ids, id: \.self) { id in
                if let f = model.file(id) { FileLine(file: f, note: nil, keep: id == group.keep) }
            }
            HStack {
                Spacer()
                Button("Set Aside Others") { model.setAside(group.extras) }
                    .help("Moves the others into a “Duplicates” folder here (you can undo)")
                Button("Move Others to Trash") { model.moveToTrash(group.extras) }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}

private struct FileLine: View {
    let file: IndexedFile
    let note: String?
    let keep: Bool
    @EnvironmentObject private var model: SorterModel

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path)).resizable().frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name).lineLimit(1).truncationMode(.middle)
                Text(location + " · " + ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)
                     + " · edited " + file.modified.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            Spacer()
            if keep {
                Text("Keep").font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.green.opacity(0.25), in: Capsule())
            }
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            Button { model.reveal(file.url) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help("Show in Finder")
        }
    }

    private var location: String {
        guard let root = model.root else { return file.url.deletingLastPathComponent().path }
        let parent = file.url.deletingLastPathComponent()
        let rel = FileSorter.relativePath(of: parent, to: root)
        return parent.path.hasPrefix(root.path) ? (rel.isEmpty ? root.lastPathComponent : root.lastPathComponent + "/" + rel)
                                                : parent.lastPathComponent
    }
}
