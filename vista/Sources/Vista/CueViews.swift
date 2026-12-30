import SwiftUI
import VistaCore

struct CueListPanel: View {
    @EnvironmentObject var e: Engine
    @State private var editing: Cue?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Cues").font(.headline)
                Spacer()
                Menu {
                    Button("Cue from what's on screen") { e.addCueFromScreen() }
                    Menu("Season change") {
                        ForEach(0..<4, id: \.self) { s in Button(ParamFormat.seasonNames[s]) { e.addSeasonCue(Float(s)) } }
                    }
                    Button("Blank cue…") { editing = Cue(name: "Cue \(e.show.cueList.cues.count + 1)") }
                } label: { Label("Add", systemImage: "plus") }
                .menuStyle(.borderlessButton).fixedSize()
                Button { e.resetCues() } label: { Image(systemName: "arrow.uturn.up") }
                    .buttonStyle(.borderless).help("Back to the top of the list (the next GO fires cue 1)")
            }
            List {
                ForEach(Array(e.show.cueList.cues.enumerated()), id: \.element.id) { i, cue in
                    CueRow(number: i + 1, cue: cue, current: i == e.position, next: i == e.position + 1)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { e.jump(to: i) }
                        .contextMenu {
                            Button("Fire now") { e.jump(to: i) }
                            Button("Edit…") { editing = cue }
                            Button("Duplicate") { var c = cue; c.id = UUID().uuidString; c.name += " copy"; e.addCue(c) }
                            Divider()
                            Button("Delete", role: .destructive) { e.deleteCue(cue.id) }
                        }
                }
                .onMove { e.moveCues(from: $0, to: $1) }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .overlay {
                if e.show.cueList.cues.isEmpty {
                    Text("No cues yet. Set up a look, then Add → Cue from what's on screen.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                }
            }
            Text("Double-click a cue to fire it. Drag to reorder. Right-click to edit.").font(.caption).foregroundStyle(.secondary)
        }
        .sheet(item: $editing) { cue in
            CueEditor(cue: cue) { saved in
                if e.show.cueList.cues.contains(where: { $0.id == saved.id }) { e.updateCue(saved) } else { e.addCue(saved) }
                editing = nil
            } cancel: { editing = nil }
            .environmentObject(e)
        }
    }
}

struct CueRow: View {
    @EnvironmentObject var e: Engine
    let number: Int
    let cue: Cue
    let current: Bool
    let next: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text("\(number)").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24, alignment: .trailing)
            Group {
                if current { Image(systemName: "play.fill").foregroundStyle(.green) }
                else if next { Image(systemName: "arrowtriangle.right").foregroundStyle(.secondary) }
                else { Color.clear }
            }
            .frame(width: 12)
            VStack(alignment: .leading, spacing: 1) {
                Text(cue.name).fontWeight(current ? .semibold : .regular).lineLimit(1)
                Text(cue.summary(presets: e.show.presets)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
        }
        .padding(.vertical, 2)
        .listRowBackground(current ? Color.green.opacity(0.18) : nil)
    }
}

struct CueEditor: View {
    @EnvironmentObject var e: Engine
    @State var cue: Cue
    var save: (Cue) -> Void
    var cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit cue").font(.title3.bold())
            Form {
                TextField("Name", text: $cue.name)
                Picker("Scene", selection: Binding(get: { cue.presetID ?? "" }, set: { cue.presetID = $0.isEmpty ? nil : $0 })) {
                    Text("Keep the current scene").tag("")
                    Divider()
                    ForEach(e.show.presets) { p in Text("\(p.engine.name): \(p.name)").tag(p.id) }
                }
                HStack {
                    TextField("Fade", value: $cue.seconds, format: .number.precision(.fractionLength(0...1)))
                        .frame(width: 140)
                    Text("seconds (0 = cut)").foregroundStyle(.secondary)
                }
                Picker("Easing", selection: $cue.easing) {
                    Text("Smooth").tag(Easing.smooth); Text("Linear").tag(Easing.linear)
                    Text("Ease in").tag(Easing.easeIn); Text("Ease out").tag(Easing.easeOut)
                }
                TextField("Notes", text: $cue.notes, axis: .vertical).lineLimit(2...4)
            }
            HStack {
                Text("Also change these settings").font(.headline)
                Spacer()
                Menu("Add setting") {
                    ForEach(ParamID.allCases.filter { cue.changes[$0.key] == nil }, id: \.self) { p in
                        Button(p.label) { cue.changes[p.key] = e.target.params[p] }
                    }
                }.fixedSize()
            }
            if cue.changes.isEmpty {
                Text(cue.presetID == nil ? "Nothing changes yet: add a setting, or pick a scene." : "Only the scene changes.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(cue.typedChanges.keys.sorted { $0.rawValue < $1.rawValue }, id: \.self) { p in
                        HStack {
                            Text(p.label).frame(width: 110, alignment: .leading)
                            Slider(value: Binding(get: { Double(cue.changes[p.key] ?? p.defaultValue) },
                                                  set: { cue.changes[p.key] = Float($0) }),
                                   in: Double(p.range.lowerBound)...Double(p.range.upperBound))
                            Text(ParamFormat.value(p, cue.changes[p.key] ?? 0)).font(.caption.monospacedDigit()).frame(width: 60, alignment: .trailing)
                            Button { cue.changes[p.key] = nil } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                        }
                    }
                }
            }
            .frame(minHeight: 80, maxHeight: 240)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { cancel() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(cue) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
