import SwiftUI
import AppKit

// MARK: - Root

struct ContentView: View {
    @EnvironmentObject private var model: SorterModel
    @State private var showPicker = false
    @State private var confirmSort = false
    @State private var editing: PlannedMove?

    var body: some View {
        NavigationSplitView {
            Sidebar(showPicker: $showPicker)
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 280)
        } detail: {
            DetailView(showPicker: $showPicker, confirmSort: $confirmSort, editing: $editing)
        }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): model.choose(url)
            case .failure(let error): model.message = error.localizedDescription
            }
        }
        .confirmationDialog("Move \(model.plan.count) files into folders?",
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
        .sheet(item: $editing) { move in
            EditSubjectSheet(move: move) { model.updateInfo(for: move.id, to: $0) }
        }
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @EnvironmentObject private var model: SorterModel
    @Binding var showPicker: Bool
    @State private var showSettings = false

    var body: some View {
        List(selection: Binding<SortMode?>(
            get: { model.mode },
            set: { if let m = $0, !model.isAnalyzing, !model.isWorking { model.mode = m } })) {
            Section("Organize") {
                ForEach(SortMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbol).tag(mode)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                Button { showPicker = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.fill").foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(model.folder?.lastPathComponent ?? "No folder chosen")
                                .font(.callout.weight(.medium)).lineLimit(1)
                            Text(model.folder == nil ? "Choose…" : "Change…")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.isAnalyzing || model.isWorking)

                Button { showSettings = true } label: {
                    Label("AI Settings", systemImage: "gearshape")
                        .font(.callout)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .popover(isPresented: $showSettings, arrowEdge: .trailing) { AISettingsView() }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
    }
}

private struct AISettingsView: View {
    @EnvironmentObject private var model: SorterModel

    var body: some View {
        Form {
            Picker("AI engine", selection: $model.engine) {
                ForEach(AIEngine.allCases) { Text($0.rawValue).tag($0) }
            }
            if model.engine == .ollama {
                TextField("Ollama model", text: $model.ollamaModel, prompt: Text("llama3.2"))
            }
            Picker("“Year” means", selection: $model.yearMeaning) {
                ForEach(YearMeaning.allCases) { Text($0.rawValue).tag($0) }
            }
            Text(model.yearMeaning == .calendar
                 ? "Files that don't state a year use their last-modified year."
                 : "Files that don't state a year level go in “Unknown Year”.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Files are read on this Mac only — nothing is uploaded.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 340)
        .disabled(model.isAnalyzing)
    }
}

// MARK: - Detail (the big colourful pane)

private enum Screen: Equatable { case welcome, ready, scanning, results, done }

private struct DetailView: View {
    @EnvironmentObject private var model: SorterModel
    @Binding var showPicker: Bool
    @Binding var confirmSort: Bool
    @Binding var editing: PlannedMove?

    private var screen: Screen {
        if model.folder == nil { return .welcome }
        if model.isAnalyzing { return .scanning }
        if !model.plan.isEmpty { return .results }
        if !model.lastMoves.isEmpty { return .done }
        return .ready
    }

    var body: some View {
        ZStack {
            Backdrop()
            Group {
                switch screen {
                case .welcome: WelcomeScreen(showPicker: $showPicker)
                case .ready: ReadyScreen(showPicker: $showPicker)
                case .scanning: ScanningScreen()
                case .results: ResultsScreen(confirmSort: $confirmSort, editing: $editing)
                case .done: DoneScreen()
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.98)))

            if model.isWorking {
                Color.black.opacity(0.35).ignoresSafeArea()
                ProgressView("Moving files…").controlSize(.large).padding(30)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: screen)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }
}

private struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.10, blue: 0.40),
                                    Color(red: 0.38, green: 0.14, blue: 0.52),
                                    Color(red: 0.07, green: 0.33, blue: 0.50)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(red: 0.95, green: 0.35, blue: 0.75).opacity(0.25))
                .frame(width: 520).blur(radius: 120).offset(x: 260, y: -220)
            Circle().fill(Color(red: 0.20, green: 0.85, blue: 0.90).opacity(0.18))
                .frame(width: 480).blur(radius: 120).offset(x: -280, y: 260)
        }
        .ignoresSafeArea()
    }
}

// MARK: Screens

private struct WelcomeScreen: View {
    @Binding var showPicker: Bool
    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            HeroIcon(symbol: "sparkles.rectangle.stack")
            Text("Bring order to your files").font(.system(size: 30, weight: .bold))
            Text("Pick a folder like Downloads or Desktop. File Sorter reads each file on your Mac\nand files it by subject, unit and year.")
                .multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.75))
            Spacer()
            OrbButton(title: "Choose", systemImage: "folder") { showPicker = true }
            Spacer().frame(height: 40)
        }
        .padding(40)
    }
}

private struct ReadyScreen: View {
    @EnvironmentObject private var model: SorterModel
    @Binding var showPicker: Bool
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            HeroIcon(symbol: model.mode.symbol)
            Text(model.mode.title).font(.system(size: 30, weight: .bold))
            Text(model.mode.explanation).foregroundStyle(.white.opacity(0.75))
            if model.looseFileCount == 0 {
                Text("“\(model.folder?.lastPathComponent ?? "")” has no loose files to sort.")
                    .font(.headline).padding(.top, 8)
                Spacer()
                OrbButton(title: "Choose", systemImage: "folder") { showPicker = true }
            } else {
                Pill(text: "\(model.looseFileCount) files in “\(model.folder?.lastPathComponent ?? "")”")
                Spacer()
                OrbButton(title: "Scan", systemImage: "sparkles") {
                    if model.mode == .subject { model.analyze() } else { model.refreshPlan() }
                }
            }
            Text(model.mode == .subject ? "Using \(model.engine.rawValue) · on-device" : " ")
                .font(.caption).foregroundStyle(.white.opacity(0.6))
            Spacer().frame(height: 24)
        }
        .padding(40)
    }
}

private struct ScanningScreen: View {
    @EnvironmentObject private var model: SorterModel
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("Reading your files…").font(.system(size: 28, weight: .bold))
            Text(model.currentFile).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(.white.opacity(0.7)).frame(maxWidth: 460)
            Spacer()
            OrbButton(title: "Stop", systemImage: "stop.fill",
                      progress: Double(model.analyzed) / Double(max(model.toAnalyze, 1))) {
                model.cancelAnalysis()
            }
            Text("\(model.analyzed) of \(model.toAnalyze)")
                .font(.callout.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
            Spacer().frame(height: 24)
        }
        .padding(40)
    }
}

private struct ResultsScreen: View {
    @EnvironmentObject private var model: SorterModel
    @Binding var confirmSort: Bool
    @Binding var editing: PlannedMove?
    @State private var openGroup: String?

    private var groups: [FolderGroup] { FolderGroup.make(from: model.plan) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text("\(model.plan.count) files → \(groups.count) \(model.mode == .subject ? "subjects" : "folders")")
                    .font(.system(size: 26, weight: .bold))
                Text(model.mode == .subject
                     ? "Check the AI's choices — open a card to edit any file."
                     : "Here's the plan. Nothing moves until you press Sort.")
                    .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.top, 36).padding(.bottom, 18)

            if let name = openGroup, let group = groups.first(where: { $0.name == name }) {
                GroupDetail(group: group, editable: model.mode == .subject,
                            onBack: { openGroup = nil }, onEdit: { editing = $0 })
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14)], spacing: 14) {
                        ForEach(groups) { group in
                            GroupCard(group: group).onTapGesture { openGroup = group.name }
                        }
                    }
                    .padding(.horizontal, 28).padding(.bottom, 12)
                }
            }

            HStack(alignment: .center) {
                if model.mode == .subject {
                    GlassButton(title: "Scan Again", systemImage: "arrow.clockwise") {
                        openGroup = nil; model.analyze()
                    }
                } else {
                    Color.clear.frame(width: 120, height: 1)
                }
                Spacer()
                OrbButton(title: "Sort", systemImage: "wand.and.stars", size: 104) { confirmSort = true }
                Spacer()
                Color.clear.frame(width: 120, height: 1)
            }
            .padding(.horizontal, 28).padding(.vertical, 18)
        }
        .onChange(of: model.plan.count) { _ in openGroup = nil }
    }
}

private struct DoneScreen: View {
    @EnvironmentObject private var model: SorterModel
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            HeroIcon(symbol: "checkmark", tint: Color(red: 0.35, green: 0.95, blue: 0.65))
            Text("All sorted").font(.system(size: 30, weight: .bold))
            Text("\(model.lastMoves.count) files moved into folders in “\(model.folder?.lastPathComponent ?? "")”.")
                .foregroundStyle(.white.opacity(0.75))
            HStack(spacing: 12) {
                GlassButton(title: "Show in Finder", systemImage: "folder") { model.revealInFinder() }
                GlassButton(title: "Undo", systemImage: "arrow.uturn.backward") { model.undo() }
            }
            .padding(.top, 8)
            Spacer()
            OrbButton(title: "Done", systemImage: "checkmark", size: 104) { model.finish() }
            Spacer().frame(height: 24)
        }
        .padding(40)
    }
}

// MARK: Results pieces

private struct FolderGroup: Identifiable {
    let name: String
    let files: [PlannedMove]
    var id: String { name }
    var subfolderCount: Int {
        Set(files.map { $0.destinationFolder.split(separator: "/").dropFirst().first.map(String.init) ?? "" })
            .filter { !$0.isEmpty }.count
    }

    static func make(from plan: [PlannedMove]) -> [FolderGroup] {
        Dictionary(grouping: plan) { String($0.destinationFolder.split(separator: "/").first ?? "Other") }
            .map { FolderGroup(name: $0.key, files: $0.value.sorted {
                ($0.destinationFolder, $0.fileName.lowercased()) < ($1.destinationFolder, $1.fileName.lowercased())
            }) }
            .sorted { $0.files.count != $1.files.count ? $0.files.count > $1.files.count : $0.name < $1.name }
    }
}

private struct GroupCard: View {
    let group: FolderGroup
    @State private var hover = false

    var body: some View {
        let tint = Palette.color(for: group.name)
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(tint.gradient).frame(width: 44, height: 44)
                Image(systemName: Palette.symbol(for: group.name)).font(.system(size: 20, weight: .semibold))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(group.name).font(.headline).lineLimit(1)
                Text(group.subfolderCount > 0
                     ? "\(group.files.count) files · \(group.subfolderCount) unit\(group.subfolderCount == 1 ? "" : "s")"
                     : "\(group.files.count) file\(group.files.count == 1 ? "" : "s")")
                    .font(.callout).foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.white.opacity(hover ? 0.16 : 0.09), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.14)))
        .scaleEffect(hover ? 1.02 : 1)
        .animation(.easeOut(duration: 0.15), value: hover)
        .onHover { hover = $0 }
        .contentShape(Rectangle())
    }
}

private struct GroupDetail: View {
    let group: FolderGroup
    let editable: Bool
    let onBack: () -> Void
    let onEdit: (PlannedMove) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onBack) {
                Label("All folders", systemImage: "chevron.left").font(.callout.weight(.medium))
            }
            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 28)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(group.files) { move in
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: move.source.path))
                                .resizable().frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(move.fileName).lineLimit(1).truncationMode(.middle)
                                Text(move.destinationFolder.replacingOccurrences(of: "/", with: "  ›  "))
                                    .font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                            }
                            Spacer()
                            if editable {
                                Button("Edit") { onEdit(move) }.buttonStyle(.borderless)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal, 28).padding(.bottom, 12)
            }
        }
    }
}

// MARK: - Reusable visuals

/// The big round glowing action button.
private struct OrbButton: View {
    let title: String
    let systemImage: String
    var progress: Double? = nil
    var size: CGFloat = 132
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(.white.opacity(0.10)).frame(width: size + 26, height: size + 26)
                if let progress {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 6).frame(width: size + 26, height: size + 26)
                    Circle().trim(from: 0, to: progress)
                        .stroke(AngularGradient(colors: [.cyan, .pink, .cyan], center: .center),
                                style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: size + 26, height: size + 26)
                        .animation(.easeOut, value: progress)
                }
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.45, blue: 0.80),
                                                  Color(red: 0.45, green: 0.35, blue: 0.98)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: size, height: size)
                    .shadow(color: Color(red: 0.98, green: 0.45, blue: 0.80).opacity(hover ? 0.8 : 0.5),
                            radius: hover ? 30 : 20)
                VStack(spacing: 6) {
                    Image(systemName: systemImage).font(.system(size: size * 0.2, weight: .semibold))
                    Text(title).font(.system(size: size * 0.14, weight: .semibold))
                }
            }
            .scaleEffect(hover ? 1.04 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: hover)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .keyboardShortcut(.defaultAction)
    }
}

private struct GlassButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.white.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
        }
        .buttonStyle(.plain)
    }
}

private struct HeroIcon: View {
    let symbol: String
    var tint: Color = .white
    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.08)).frame(width: 150, height: 150)
            Circle().fill(.white.opacity(0.10)).frame(width: 112, height: 112)
            Image(systemName: symbol).font(.system(size: 50, weight: .medium)).foregroundStyle(tint)
        }
    }
}

private struct Pill: View {
    let text: String
    var body: some View {
        Text(text).font(.callout.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(.white.opacity(0.12), in: Capsule())
    }
}

extension SortMode {
    var title: String {
        switch self {
        case .subject: return "Smart Sort"
        case .type: return "By Type"
        case .month: return "By Month"
        case .fileExtension: return "By Extension"
        }
    }
    var symbol: String {
        switch self {
        case .subject: return "sparkles"
        case .type: return "square.grid.2x2"
        case .month: return "calendar"
        case .fileExtension: return "doc.text.magnifyingglass"
        }
    }
}

/// Picks an icon and a stable colour for each folder/subject card.
private enum Palette {
    private static let symbols: [(keys: [String], symbol: String)] = [
        (["math", "algebra", "calculus", "statistic"], "function"),
        (["biolog"], "leaf.fill"),
        (["chem"], "testtube.2"),
        (["physic"], "atom"),
        (["english", "literature", "writing"], "text.book.closed.fill"),
        (["history"], "building.columns.fill"),
        (["geograph"], "globe.europe.africa.fill"),
        (["computer", "coding", "programming"], "chevron.left.forwardslash.chevron.right"),
        (["art", "design"], "paintpalette.fill"),
        (["music"], "music.note"),
        (["french", "spanish", "german", "chinese", "japanese", "latin", "language"], "character.bubble.fill"),
        (["econ", "business"], "chart.line.uptrend.xyaxis"),
        (["physical education", "sport"], "figure.run"),
        (["unsorted", "other"], "questionmark.folder.fill"),
        (["image"], "photo.fill"), (["video"], "film.fill"), (["audio"], "waveform"),
        (["pdf"], "doc.richtext.fill"), (["document"], "doc.text.fill"),
        (["spreadsheet"], "tablecells.fill"), (["presentation"], "rectangle.on.rectangle"),
        (["archive"], "archivebox.fill"), (["code"], "chevron.left.forwardslash.chevron.right"),
        (["font"], "textformat"), (["installer"], "shippingbox.fill"), (["application"], "app.fill"),
    ]

    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        if n.range(of: #"^\d{4}-\d{2}$"#, options: .regularExpression) != nil { return "calendar" }
        // Match whole words (so "Second Language" isn't Economics and "Earth" isn't Art).
        let words = n.split { !$0.isLetter }.map(String.init)
        func matches(_ key: String) -> Bool {
            key.contains(" ") ? n.contains(key) : words.contains { $0.hasPrefix(key) }
        }
        return symbols.first { $0.keys.contains(where: matches) }?.symbol ?? "folder.fill"
    }

    static func color(for name: String) -> Color {
        let hash = name.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return Color(hue: Double(hash % 360) / 360, saturation: 0.6, brightness: 0.9)
    }
}

// MARK: - Edit sheet

/// Lets you fix the AI's guess for one file before sorting.
struct EditSubjectSheet: View {
    let move: PlannedMove
    let onSave: (SubjectInfo) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var subject = ""
    @State private var unit = ""
    @State private var year = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(move.fileName).font(.headline).lineLimit(2)
            Form {
                TextField("Subject", text: $subject)
                TextField("Unit", text: $unit)
                TextField("Year", text: $year)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(SubjectInfo(subject: subject, unit: unit, year: year))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            subject = move.info?.subject ?? ""
            unit = move.info?.unit ?? ""
            year = move.info?.year ?? ""
        }
    }
}
