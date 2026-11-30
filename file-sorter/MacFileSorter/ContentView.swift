import SwiftUI
import AppKit

enum ActiveSheet: Identifiable {
    case editFile(String)
    case editGroup(name: String, ids: [String])
    case options
    case pinned
    case course
    case duplicates

    var id: String {
        switch self {
        case .editFile(let id): return "file:" + id
        case .editGroup(let name, _): return "group:" + name
        case .options: return "options"
        case .pinned: return "pinned"
        case .course: return "course"
        case .duplicates: return "duplicates"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: SorterModel
    @State private var showPicker = false
    @State private var confirmSort = false
    @State private var sheet: ActiveSheet?

    var body: some View {
        NavigationSplitView {
            Sidebar(showPicker: $showPicker, sheet: $sheet)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 340)
        } detail: {
            DetailView(showPicker: $showPicker, confirmSort: $confirmSort, sheet: $sheet)
        }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): model.choose(url)
            case .failure(let error): model.message = error.localizedDescription
            }
        }
        .confirmationDialog("Move \(model.includedCount) files into folders inside “\(model.scopeName)”?",
                            isPresented: $confirmSort, titleVisibility: .visible) {
            Button("Sort Files") { model.sort() }
        } message: {
            Text("Nothing is deleted or overwritten. You can undo afterwards.")
        }
        .alert("File Sorter", isPresented: Binding(get: { model.message != nil },
                                                   set: { if !$0 { model.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.message ?? "")
        }
        .onAppear {
            // Demo/screenshot mode: open a sheet shortly after launch, like a person would.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                switch model.demoValue("--demo-sheet") {
                case "course": sheet = .course
                case "options": sheet = .options
                case "duplicates": sheet = .duplicates
                default: break
                }
            }
        }
        .sheet(item: $sheet) { which in
            Group {
                switch which {
                case .editFile(let id): EditFileSheet(fileID: id)
                case .editGroup(let name, let ids): EditGroupSheet(name: name, ids: ids)
                case .options: OptionsView()
                case .pinned: PinnedSheet()
                case .course: CourseSetupSheet()
                case .duplicates: DuplicatesSheet()
                }
            }
            .environmentObject(model)
        }
    }
}

// MARK: - Sidebar: the folder tree

private struct Sidebar: View {
    @EnvironmentObject private var model: SorterModel
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var updater = Updater.shared
    @Binding var showPicker: Bool
    @Binding var sheet: ActiveSheet?
    @State private var pickCombine = false

    var body: some View {
        List(selection: Binding<String?>(
            get: { model.scopeURL?.path },
            set: { path in
                guard let path, let node = model.tree?.find(path) else { return }
                model.select(node)
            })) {
            if let tree = model.tree {
                Section("Folder") {
                    FolderRow(node: tree, isRoot: true).tag(tree.id)
                }
                if let children = tree.childNodes {
                    Section("Subfolders") {
                        OutlineGroup(children, children: \.childNodes) { node in
                            FolderRow(node: node, isRoot: false).tag(node.id)
                        }
                    }
                }
                Section {
                    ForEach(model.combineSources, id: \.self) { source in
                        HStack {
                            Label(source.lastPathComponent, systemImage: "tray.and.arrow.down")
                                .lineLimit(1)
                            Spacer()
                            Text("\(model.combineSourceFileCount(source))")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .help(source.path)
                        .contextMenu {
                            Button("Stop Combining “\(source.lastPathComponent)”") { model.removeCombineSource(source) }
                            Button("Show in Finder") { model.reveal(source) }
                        }
                    }
                    Button { pickCombine = true } label: {
                        Label("Add Folders to Combine…", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.isAnalyzing || model.isWorking)
                } header: {
                    Text("Combine into “\(model.scopeName)”")
                }
            }
        }
        .fileImporter(isPresented: $pickCombine, allowedContentTypes: [.folder], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.addCombineSources(urls) }
        }
        .listStyle(.sidebar)
        .overlay {
            if model.tree == nil {
                VStack(spacing: 8) {
                    if model.isScanning { ProgressView() }
                    Text(model.isScanning ? "Scanning…" : "No folder chosen")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                Button { showPicker = true } label: {
                    Label(model.root == nil ? "Choose Folder…" : "Change Folder…", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.plain)
                .disabled(model.isAnalyzing || model.isWorking)

                if updater.updateAvailable {
                    Button { updater.check(userInitiated: true, from: model.id) } label: {
                        Label("Update to \(updater.latest?.version ?? "new version")", systemImage: "arrow.down.circle.fill")
                            .foregroundStyle(.tint)
                    }
                    .buttonStyle(.plain)
                }

                Button { openWindow(id: "sorter") } label: {
                    Label("New Window", systemImage: "macwindow.badge.plus")
                }
                .buttonStyle(.plain)
                .help("Sort another folder at the same time (⌘N)")

                Button { sheet = .course } label: {
                    Label("Subjects & Units…", systemImage: "books.vertical")
                }
                .buttonStyle(.plain)

                Button { sheet = .options } label: {
                    Label("Options…", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.plain)
                .keyboardShortcut(",", modifiers: .command)

                HStack {
                    Text("\(model.memoryCount) files learned from")
                    Spacer()
                    Button("v\(Updater.currentVersion)") { updater.check(userInitiated: true, from: model.id) }
                        .buttonStyle(.plain)
                        .help("Check for Updates…")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
    }
}

private struct FolderRow: View {
    @EnvironmentObject private var model: SorterModel
    let node: FolderNode
    let isRoot: Bool

    var body: some View {
        let skipped = !isRoot && model.isSkipped(node)
        HStack {
            Label(node.name, systemImage: isRoot ? "folder.fill" : (skipped ? "eye.slash" : "folder"))
                .lineLimit(1)
            Spacer()
            Text("\(node.fileCount)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .opacity(skipped ? 0.45 : 1)
        .help(skipped ? "Skipped: left out when sorting the folders above it" : "")
        .contextMenu {
            if !isRoot {
                if model.isDirectlySkipped(node) {
                    Button("Stop Skipping “\(node.name)”") { model.toggleSkip(node) }
                } else if skipped {
                    Text("Skipped because a folder above it is skipped")
                } else {
                    Button("Skip This Folder") { model.toggleSkip(node) }
                }
            }
            Button("Show in Finder") { model.reveal(node.url) }
        }
    }
}

// MARK: - Options

private struct OptionsView: View {
    @EnvironmentObject private var model: SorterModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmForget = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Engine", selection: $model.engine) {
                        ForEach(AIEngine.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if model.engine == .ollama {
                        TextField("Ollama model", text: $model.ollamaModel, prompt: Text(SorterModel.recommendedOllamaModel))
                        Picker("Preset", selection: $model.ollamaModel) {
                            Text("Custom").tag(model.ollamaModel)
                            Text("DeepSeek-R1 8B (thinks first, most careful, slower)").tag("deepseek-r1:8b")
                            Text("Qwen 2.5 7B (fast and accurate)").tag("qwen2.5:7b")
                            Text("Qwen 2.5 3B (for 8 GB Macs)").tag("qwen2.5:3b")
                            Text("Llama 3.1 8B").tag("llama3.1:8b")
                        }
                        if OllamaProfile(model: model.ollamaModel).isReasoning {
                            Text("Reasoning model: it works through each unclear file before answering, so it takes roughly 10–60 seconds per file. Only files the topic words can't settle are sent to it.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Text("Download it once in Terminal:  ollama pull \(model.ollamaModel)")
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        if model.ollamaModel != SorterModel.recommendedOllamaModel {
                            Button("Use \(SorterModel.recommendedOllamaModel) (best for your \(SorterModel.memoryGB) GB Mac)") {
                                model.ollamaModel = SorterModel.recommendedOllamaModel
                            }
                        }
                    }
                    Picker("“Year” means", selection: $model.yearMeaning) {
                        ForEach(YearMeaning.allCases) { Text($0.rawValue).tag($0) }
                    }
                } header: {
                    Text("AI model")
                } footer: {
                    Text("Most files are now sorted by the topic words in Subjects & Units, with no AI needed. The AI only decides the unclear ones. Apple Intelligence is built in but small. For better results, install Ollama (ollama.com, drag it into Applications; no admin needed), run “ollama pull \(SorterModel.recommendedOllamaModel)” in Terminal, then choose Ollama here.")
                }

                if model.yearMeaning == .schoolPeriods {
                    Section {
                        ForEach($model.schoolPeriods) { $period in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    TextField("Name", text: $period.name, prompt: Text("e.g. Year 12"))
                                    Button(role: .destructive) {
                                        let id = period.id
                                        model.schoolPeriods.removeAll { $0.id == id }
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(model.schoolPeriods.count <= 1)
                                }
                                HStack {
                                    DatePicker("From", selection: $period.start, displayedComponents: .date)
                                    DatePicker("To", selection: $period.end, displayedComponents: .date)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        Button("Add Earlier School Year") { model.addSchoolPeriod() }
                    } header: {
                        Text("School years")
                    } footer: {
                        Text("Each file goes into the school year its date falls in (the earlier of when it was created or last changed). Files outside every range use their calendar year. Changing these re-sorts instantly, with no re-analysis.")
                    }
                }

                Section {
                    Toggle("Learn from files I've sorted and corrected", isOn: $model.useLearning)
                    if model.useLearning {
                        Slider(value: $model.strictness, in: 0.80...0.97) {
                            Text("Match strictness")
                        } minimumValueLabel: {
                            Text("Loose").font(.caption)
                        } maximumValueLabel: {
                            Text("Strict").font(.caption)
                        }
                    }
                    LabeledContent("Remembered files", value: "\(model.memoryCount)")
                    Button("Forget Everything Learned…", role: .destructive) { confirmForget = true }
                        .disabled(model.memoryCount == 0)
                } header: {
                    Text("Learning")
                } footer: {
                    Text("Every analysed file gets a vector: 512 numbers describing what it's about, made on this Mac. When a new file is a near-copy of one you've already sorted (another quiz or worksheet in the same series, a new version of a document), it's filed the same way instantly, with no AI call. Close matches are also shown to the AI as examples. Looser = more instant matches, but more mistakes.")
                }

                Section {
                    Toggle("Save labels on each file", isOn: $model.writeLabelsToFiles)
                } header: {
                    Text("File labels")
                } footer: {
                    Text("Stores the subject, unit, year and vector in a small hidden tag on the file (an extended attribute, about 1 KB). It moves with the file, so nothing is analysed twice, even after quitting. If off, labels last until you quit.")
                }

                Section {
                    TextField("Always skip folders named", text: $model.skippedFolderNames,
                              prompt: Text("e.g. Subs, Games"))
                    if model.skippedFolders.isEmpty {
                        Text("No individual folders skipped. Right-click a folder in the sidebar to skip it.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(model.skippedFolders, id: \.self) { path in
                        HStack {
                            Image(systemName: "eye.slash").foregroundStyle(.secondary)
                            Text(model.root.map { FileSorter.relativePath(of: URL(fileURLWithPath: path), to: $0) } ?? path)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Stop Skipping") { model.skippedFolders.removeAll { $0 == path } }
                                .buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text("Skipped folders")
                } footer: {
                    Text("Files in skipped folders are left out when you analyse or sort a folder above them. You can still select a skipped folder in the sidebar and sort it on its own. Separate names with commas; matching ignores capital letters.")
                }

                Section("What to sort") {
                    Toggle("Leave files the AI can't place where they are", isOn: $model.leaveUnknownInPlace)
                    Toggle("Skip apps and installers", isOn: $model.skipAppsAndInstallers)
                    TextField("Ignore these extensions", text: $model.ignoredExtensions, prompt: Text("e.g. tmp, log, part"))
                }

                Section("After sorting") {
                    Toggle("Remove folders left empty", isOn: $model.removeEmptyFolders)
                    Toggle("Put identical copies in a “Duplicates” folder", isOn: $model.setAsideDuplicates)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 520)
        .frame(minHeight: 380, idealHeight: 600, maxHeight: 640)
        .confirmationDialog("Forget all \(model.memoryCount) learned files?", isPresented: $confirmForget) {
            Button("Forget", role: .destructive) { model.forgetLearning() }
        } message: {
            Text("Labels already saved on your files are kept. The app just stops using them as examples.")
        }
    }
}

// MARK: - Edit sheets

/// Fix the label for one file, pin it, or have it analysed again.
private struct EditFileSheet: View {
    let fileID: String
    @EnvironmentObject private var model: SorterModel
    @Environment(\.dismiss) private var dismiss
    @State private var subject = ""
    @State private var unit = ""
    @State private var year = ""
    @State private var pinned = false

    var body: some View {
        let file = model.file(fileID)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if let file {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                        .resizable().frame(width: 40, height: 40)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(file?.name ?? "").font(.headline).lineLimit(2)
                    if let meta = file?.meta, file?.hasCurrentLabel == true {
                        HStack(spacing: 6) {
                            SourceBadge(source: meta.source, confidence: meta.confidence)
                            if meta.vector != nil { Text("has vector").font(.caption).foregroundStyle(.secondary) }
                        }
                        if let file, let from = meta.dateFrom {
                            Text("Year from \(from)" + (meta.writtenYear == nil
                                 ? ": " + model.workDate(file).formatted(date: .abbreviated, time: .omitted) : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Form {
                TextField("Subject", text: $subject)
                TextField("Unit", text: $unit)
                TextField("Year", text: $year)
                Toggle("Pin: never move this file", isOn: $pinned)
            }
            .formStyle(.grouped)
            HStack {
                Button("Show in Finder") { model.reveal(file?.url) }
                Button("Analyze Again") {
                    model.analyze(only: [fileID])
                    dismiss()
                }
                .disabled(model.isAnalyzing)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let info = file.flatMap { model.effectiveInfo($0) } ?? file?.meta?.info
                    // Only send fields you actually changed.
                    model.edit([fileID],
                               subject: subject != (info?.subject ?? "") ? subject : nil,
                               unit: unit != (info?.unit ?? "") ? unit : nil,
                               year: year != (info?.year ?? "") ? year : nil,
                               pinned: pinned)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            let file = model.file(fileID)
            let info = file.flatMap { model.effectiveInfo($0) } ?? file?.meta?.info
            subject = info?.subject ?? ""
            unit = info?.unit ?? ""
            year = info?.year ?? ""
            pinned = file?.meta?.pinned ?? false
        }
    }
}

/// Change subject / unit / year for a whole group at once (e.g. rename "Maths" → "Mathematics").
private struct EditGroupSheet: View {
    let name: String
    let ids: [String]
    @EnvironmentObject private var model: SorterModel
    @Environment(\.dismiss) private var dismiss
    @State private var subject = ""
    @State private var unit = ""
    @State private var year = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit \(ids.count) files in “\(name)”").font(.headline)
            Text("Fill in only what you want to change. Empty fields are left as they are.")
                .font(.callout).foregroundStyle(.secondary)
            Form {
                TextField("Subject", text: $subject, prompt: Text("Keep as is"))
                TextField("Unit", text: $unit, prompt: Text("Keep as is"))
                TextField("Year", text: $year, prompt: Text("Keep as is"))
            }
            .formStyle(.grouped)
            HStack {
                Button("Pin All") { model.edit(ids, pinned: true); dismiss() }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    model.edit(ids, subject: subject, unit: unit, year: year)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(subject.isEmpty && unit.isEmpty && year.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

/// Pinned files never move. This is where you unpin them.
private struct PinnedSheet: View {
    @EnvironmentObject private var model: SorterModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let pinned = model.pinnedInScope()
        VStack(alignment: .leading, spacing: 12) {
            Text("Pinned files in “\(model.scopeName)”").font(.headline)
            if pinned.isEmpty {
                Text("No pinned files.").foregroundStyle(.secondary)
            } else {
                List(pinned) { file in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                            .resizable().frame(width: 20, height: 20)
                        Text(file.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Unpin") { model.edit([file.id], pinned: false) }
                    }
                }
                .frame(minHeight: 200)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
