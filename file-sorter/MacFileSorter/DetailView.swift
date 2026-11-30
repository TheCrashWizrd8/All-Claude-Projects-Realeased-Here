import SwiftUI
import AppKit

/// The big colourful pane on the right.
struct DetailView: View {
    @EnvironmentObject private var model: SorterModel
    @Binding var showPicker: Bool
    @Binding var confirmSort: Bool
    @Binding var sheet: ActiveSheet?

    private enum Screen: Equatable { case welcome, scanning, done, scope }

    private var screen: Screen {
        if model.root == nil { return .welcome }
        if model.justSorted != nil && !model.isWorking { return .done }
        if model.tree == nil { return .scanning }
        return .scope
    }

    var body: some View {
        ZStack {
            Backdrop()
            Group {
                switch screen {
                case .welcome: WelcomeScreen(showPicker: $showPicker)
                case .scanning: ScanningScreen()
                case .done: DoneScreen()
                case .scope: ScopeScreen(confirmSort: $confirmSort, sheet: $sheet)
                }
            }
            .transition(.opacity)

            if model.isWorking {
                Color.black.opacity(0.35).ignoresSafeArea()
                ProgressView("Moving files…").controlSize(.large).padding(30)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: screen)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }
}

// MARK: - Simple screens

private struct WelcomeScreen: View {
    @Binding var showPicker: Bool
    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            HeroIcon(symbol: "sparkles.rectangle.stack")
            Text("Bring order to your files").font(.system(size: 30, weight: .bold))
            Text("Pick a big folder like Documents or Downloads. It's scanned once, then you can sort\nthe whole thing or any subfolder by subject, unit and year.")
                .multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.75))
            Spacer()
            OrbButton(title: "Choose", systemImage: "folder") { showPicker = true }
                .keyboardShortcut(.defaultAction)
            Spacer().frame(height: 40)
        }
        .padding(40)
    }
}

private struct ScanningScreen: View {
    var body: some View {
        VStack(spacing: 18) {
            ProgressView().controlSize(.large)
            Text("Indexing folder…").font(.title2.bold())
            Text("Reading file names and saved labels. No AI yet.").foregroundStyle(.white.opacity(0.7))
        }
    }
}

private struct DoneScreen: View {
    @EnvironmentObject private var model: SorterModel
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            HeroIcon(symbol: "checkmark", tint: Color(red: 0.35, green: 0.95, blue: 0.65))
            Text("All sorted").font(.system(size: 30, weight: .bold))
            Text("\(model.justSorted ?? 0) files moved into folders in “\(model.scopeName)”.")
                .foregroundStyle(.white.opacity(0.75))
            HStack(spacing: 12) {
                GlassButton(title: "Show in Finder", systemImage: "folder") { model.reveal() }
                GlassButton(title: "Undo", systemImage: "arrow.uturn.backward", enabled: !model.lastMoves.isEmpty) {
                    model.undo()
                }
            }
            .padding(.top, 8)
            Spacer()
            OrbButton(title: "Done", systemImage: "checkmark", size: 104) { model.finish() }
                .keyboardShortcut(.defaultAction)
            Spacer().frame(height: 24)
        }
        .padding(40)
    }
}

// MARK: - The main screen for the selected folder

private struct ScopeScreen: View {
    @EnvironmentObject private var model: SorterModel
    @Binding var confirmSort: Bool
    @Binding var sheet: ActiveSheet?
    @State private var openGroup: String?
    @State private var confirmFresh = false

    private var groups: [FolderGroup] { FolderGroup.make(from: model.plan) }

    var body: some View {
        VStack(spacing: 0) {
            header
            statsStrip
            Group {
                if let name = openGroup, let group = groups.first(where: { $0.name == name }) {
                    GroupDetail(group: group, showSubfolders: model.includeSubfolders,
                                onBack: { openGroup = nil }, sheet: $sheet)
                } else if model.plan.isEmpty {
                    emptyState
                } else {
                    cardGrid
                }
            }
            .frame(maxHeight: .infinity)
            bottomBar
        }
        .onChange(of: model.scopeURL) { _ in openGroup = nil }
        .onChange(of: groups.count) { _ in openDemoGroup() }
        .onAppear { openDemoGroup() }
        .onChange(of: groups.map(\.name)) { names in
            if let open = openGroup, !names.contains(open) { openGroup = nil }
        }
    }

    private func openDemoGroup() {
        if openGroup == nil, let demo = model.demoValue("--demo-group"), groups.contains(where: { $0.name == demo }) {
            openGroup = demo
        }
    }

    // Title, breadcrumb and the main controls.
    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.scopeName).font(.system(size: 28, weight: .bold)).lineLimit(1)
                    if model.scopeBreadcrumb.count > 1 {
                        Text(model.scopeBreadcrumb.joined(separator: "  ›  "))
                            .font(.callout).foregroundStyle(.white.opacity(0.65)).lineLimit(1).truncationMode(.head)
                    }
                }
                Spacer()
                Menu {
                    Button("Re-sort From Scratch…") { confirmFresh = true }
                        .disabled(model.isAnalyzing || model.mode != .subject)
                    Button("Duplicates & Clutter…") { sheet = .duplicates }
                    Divider()
                    Button("Analyze Everything Here Again") { model.reanalyzeScope() }
                        .disabled(model.isAnalyzing || model.mode != .subject)
                    Button("Clear AI Labels Here") { model.clearAILabels() }
                        .disabled(model.isAnalyzing)
                    Button("Pinned Files…") { sheet = .pinned }
                    Divider()
                    Button("Rescan Folder") { model.rescan() }
                    Button("Show in Finder") { model.reveal() }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .confirmationDialog("Re-sort “\(model.scopeName)” from scratch?", isPresented: $confirmFresh) {
                    Button("Start Over, Keep Labels I Set") { model.startFresh(keepMine: true) }
                    Button("Start Over Completely") { model.startFresh(keepMine: false) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Every file here is read again and given a new place, ignoring the folders it's in now and anything learned before. Nothing moves until you press Sort, and old folders left empty are removed afterwards. Pinned files stay put.")
                }
            }

            // Two flexible rows so nothing is ever wider than the window.
            HStack(spacing: 12) {
                Picker("Sort by", selection: $model.mode) {
                    ForEach(SortMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 8)
                Toggle("Include subfolders", isOn: $model.includeSubfolders)
                    .toggleStyle(.switch)
                    .fixedSize()
                    .help("Also sort files that are inside this folder's subfolders")
            }
            .disabled(model.isWorking)
        }
        .padding(.horizontal, 28)
        .padding(.top, 30)
    }

    private var statsStrip: some View {
        let s = model.stats
        return HStack(spacing: 12) {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Pill(symbol: "doc.on.doc", text: "\(s.files) files")
                if model.mode == .subject {
                    Pill(symbol: "tag", text: "\(s.labelled) labelled")
                    if s.needsAnalysis > 0 { Pill(symbol: "sparkles", text: "\(s.needsAnalysis) need analysis") }
                }
                if s.fromOtherFolders > 0 {
                    Pill(symbol: "tray.and.arrow.down", text: "\(s.fromOtherFolders) from combined folders")
                        .help("Files from the folders under “Combine into” in the sidebar will be moved into this folder")
                }
                if s.inPlace > 0 { Pill(symbol: "checkmark.circle", text: "\(s.inPlace) already in place") }
                if s.duplicates > 0 {
                    Button { sheet = .duplicates } label: {
                        Pill(symbol: "plus.square.on.square", text: "\(s.duplicates) duplicate\(s.duplicates == 1 ? "" : "s")")
                    }
                    .buttonStyle(.plain)
                    .help("Identical copies and older versions. Click to review them.")
                }
                if s.clutter > 0 {
                    Button { sheet = .duplicates } label: { Pill(symbol: "trash", text: "\(s.clutter) clutter") }
                        .buttonStyle(.plain)
                        .help("Empty files, leftover lock files and unfinished downloads. Click to review them.")
                }
                if s.pinned > 0 {
                    Button { sheet = .pinned } label: { Pill(symbol: "pin.fill", text: "\(s.pinned) pinned") }
                        .buttonStyle(.plain)
                }
                if s.skipped > 0 { Pill(symbol: "line.3.horizontal.decrease", text: "\(s.skipped) filtered out") }
                if s.inSkippedFolders > 0 {
                    Pill(symbol: "eye.slash", text: "\(s.inSkippedFolders) in skipped folders")
                        .help("Right-click a folder in the sidebar, or open Options, to change which folders are skipped")
                }
            }
          }
          if model.mode == .subject {
              Menu {
                  Picker("Folder layout", selection: $model.template) {
                      ForEach(FolderTemplate.allCases) { Text($0.rawValue).tag($0) }
                  }
                  .pickerStyle(.inline)
              } label: {
                  Label(model.template.rawValue, systemImage: "folder.badge.gearshape")
              }
              .menuStyle(.borderlessButton)
              .fixedSize()
              .help("How folders are nested")
              .disabled(model.isWorking)
          }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 16) {
            if model.isAnalyzing {
                HeroIcon(symbol: "sparkles")
                Text(model.freshStart ? "Starting over: reading every file…" : "Reading your files…").font(.title2.bold())
                Text("Cards appear as files are analysed.").foregroundStyle(.white.opacity(0.7))
            } else if model.mode == .subject && model.stats.needsAnalysis > 0 {
                Text(model.stats.needsAnalysis == 1 ? "1 file hasn't been analysed yet"
                     : "\(model.stats.needsAnalysis) files haven't been analysed yet")
                    .font(.title2.bold())
                Text(model.includeSubfolders
                     ? "Includes files in subfolders. Labels are saved on each file, so this only happens once."
                     : "Turn on “Include subfolders” to analyse everything below this folder too.")
                    .foregroundStyle(.white.opacity(0.7))
                OrbButton(title: "Analyze", systemImage: "sparkles") { model.analyze() }
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, 10)
            } else if model.stats.files == 0 {
                HeroIcon(symbol: "tray")
                Text("No files here").font(.title2.bold())
                if !model.includeSubfolders {
                    Text("Turn on “Include subfolders” to sort the files inside its subfolders.")
                        .foregroundStyle(.white.opacity(0.7))
                }
            } else {
                HeroIcon(symbol: "checkmark", tint: Color(red: 0.35, green: 0.95, blue: 0.65))
                Text("Everything here is in place").font(.title2.bold())
            }
        }
        .multilineTextAlignment(.center)
        .padding(30)
    }

    private var cardGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14)], spacing: 14) {
                ForEach(groups) { group in
                    GroupCard(group: group)
                        .onTapGesture { openGroup = group.name }
                        .contextMenu {
                            Button("Open") { openGroup = group.name }
                            Button("Include All") { model.setIncluded(group.ids, true) }
                            Button("Exclude All") { model.setIncluded(group.ids, false) }
                            if model.mode == .subject {
                                Button("Edit All…") { sheet = .editGroup(name: group.name, ids: group.ids) }
                            }
                        }
                }
            }
            .padding(.horizontal, 28).padding(.bottom, 12)
        }
    }

    private var bottomBar: some View {
        HStack(alignment: .center, spacing: 16) {
            Group {
                if model.isAnalyzing {
                    AnalysisProgress()
                } else if model.mode == .subject && model.stats.needsAnalysis > 0 && !model.plan.isEmpty {
                    GlassButton(title: "Analyze \(model.stats.needsAnalysis) More", systemImage: "sparkles") {
                        model.analyze()
                    }
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !model.plan.isEmpty {
                OrbButton(title: "Sort \(model.includedCount)", systemImage: "wand.and.stars", size: 96,
                          enabled: model.includedCount > 0 && !model.isAnalyzing) { confirmSort = true }
                    .keyboardShortcut(.defaultAction)
                    .help(model.isAnalyzing ? "Wait for analysis to finish, or stop it" : "Move the checked files")
            }

            Group {
                let unchecked = model.plan.count - model.includedCount
                if unchecked > 0 {
                    Text("\(unchecked) unchecked file\(unchecked == 1 ? "" : "s") will stay put")
                        .font(.caption).foregroundStyle(.white.opacity(0.65))
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 28).padding(.vertical, 16)
        .background(.black.opacity(0.12))
    }
}

private struct AnalysisProgress: View {
    @EnvironmentObject private var model: SorterModel
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 4)
                Circle().trim(from: 0, to: Double(model.analyzed) / Double(max(model.toAnalyze, 1)))
                    .stroke(AngularGradient(colors: [.cyan, .pink, .cyan], center: .center),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Analysing \(min(model.analyzed + 1, model.toAnalyze)) of \(model.toAnalyze)")
                    .font(.callout.weight(.medium).monospacedDigit())
                Text(model.currentFile).font(.caption).foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: 220, alignment: .leading)
            GlassButton(title: "Stop", systemImage: "stop.fill") { model.cancelAnalysis() }
        }
    }
}

// MARK: - Cards and the file list

struct FolderGroup: Identifiable {
    let name: String
    let files: [PlannedMove]
    var id: String { name }
    var ids: [String] { files.map(\.fileID) }
    var includedCount: Int { files.filter(\.included).count }
    var subfolderCount: Int {
        Set(files.compactMap { $0.destinationFolder.split(separator: "/").dropFirst().first.map(String.init) }).count
    }

    static func make(from plan: [PlannedMove]) -> [FolderGroup] {
        Dictionary(grouping: plan) { String($0.destinationFolder.split(separator: "/").first ?? "Other") }
            .map { FolderGroup(name: $0.key, files: $0.value) }
            .sorted { $0.files.count != $1.files.count ? $0.files.count > $1.files.count : $0.name < $1.name }
    }
}

private struct GroupCard: View {
    let group: FolderGroup
    @State private var hover = false

    var body: some View {
        let tint = Palette.color(for: group.name)
        let allIn = group.includedCount == group.files.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(tint.gradient).frame(width: 44, height: 44)
                    Image(systemName: Palette.symbol(for: group.name)).font(.system(size: 20, weight: .semibold))
                }
                Spacer()
                if !allIn {
                    Text("\(group.includedCount)/\(group.files.count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.white.opacity(0.15), in: Capsule())
                        .help("Checked files / all files")
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(group.name).font(.headline).lineLimit(1)
                let files = "\(group.files.count) file\(group.files.count == 1 ? "" : "s")"
                Text(group.subfolderCount > 0
                     ? "\(files) · \(group.subfolderCount) folder\(group.subfolderCount == 1 ? "" : "s") inside"
                     : files)
                    .font(.callout).foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.white.opacity(hover ? 0.16 : 0.09), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.14)))
        .opacity(group.includedCount == 0 ? 0.55 : 1)
        .scaleEffect(hover ? 1.02 : 1)
        .animation(.easeOut(duration: 0.15), value: hover)
        .onHover { hover = $0 }
        .contentShape(Rectangle())
    }
}

private struct GroupDetail: View {
    @EnvironmentObject private var model: SorterModel
    let group: FolderGroup
    let showSubfolders: Bool
    let onBack: () -> Void
    @Binding var sheet: ActiveSheet?

    var body: some View {
        let allIn = group.includedCount == group.files.count
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button(action: onBack) {
                    Label("All folders", systemImage: "chevron.left").font(.callout.weight(.medium))
                }
                .buttonStyle(.plain).foregroundStyle(.white.opacity(0.8))
                Text(group.name).font(.headline)
                Spacer()
                GlassButton(title: allIn ? "Uncheck All" : "Check All",
                            systemImage: allIn ? "square" : "checkmark.square") {
                    model.setIncluded(group.ids, !allIn)
                }
                if model.mode == .subject {
                    GlassButton(title: "Edit All…", systemImage: "pencil") {
                        sheet = .editGroup(name: group.name, ids: group.ids)
                    }
                }
            }
            .padding(.horizontal, 28)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(group.files) { move in
                        FileRow(move: move, showFrom: showSubfolders, sheet: $sheet)
                    }
                }
                .padding(.horizontal, 28).padding(.bottom, 12)
            }
        }
    }
}

private struct FileRow: View {
    @EnvironmentObject private var model: SorterModel
    let move: PlannedMove
    let showFrom: Bool
    @Binding var sheet: ActiveSheet?

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(get: { move.included },
                                     set: { model.setIncluded([move.fileID], $0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
            Image(nsImage: NSWorkspace.shared.icon(forFile: move.source.path))
                .resizable().frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(move.fileName).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    Text("→ " + move.destinationFolder.replacingOccurrences(of: "/", with: " › "))
                    if (showFrom || move.fromOtherFolder) && !move.currentFolder.isEmpty {
                        Text("from " + move.currentFolder.replacingOccurrences(of: "/", with: " › "))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let source = move.labelSource {
                SourceBadge(source: source, confidence: move.confidence)
            }
            if model.mode == .subject {
                Button("Edit") { sheet = .editFile(move.fileID) }.buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .opacity(move.included ? 1 : 0.5)
        .contextMenu {
            Button("Show in Finder") { model.reveal(move.source) }
            if model.mode == .subject {
                Button("Edit…") { sheet = .editFile(move.fileID) }
                Button("Analyze Again") { model.analyze(only: [move.fileID]) }.disabled(model.isAnalyzing)
                Button("Pin (Never Move)") { model.edit([move.fileID], pinned: true) }
            }
        }
    }
}
