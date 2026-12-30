import SwiftUI
import VistaCore

struct PresetsView: View {
    @EnvironmentObject var e: Engine

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Click a preset to fade to it over \(ParamFormat.seconds(e.transitionSeconds)). Right-click for more.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(EngineID.allCases, id: \.self) { engine in
                    let list = e.show.presets.filter { $0.engine == engine }
                    if !list.isEmpty {
                        Text(engine.name).font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 168, maximum: 220), spacing: 10)], spacing: 10) {
                            ForEach(list) { p in PresetTile(preset: p) }
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }
}

struct PresetTile: View {
    @EnvironmentObject var e: Engine
    let preset: Preset

    var body: some View {
        let selected = e.target.presetID == preset.id
        Button { e.take(preset) } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    if let img = e.thumbnails[preset.id] {
                        Image(nsImage: img).resizable().aspectRatio(16.0 / 9.0, contentMode: .fill)
                    } else {
                        Rectangle().fill(Color.secondary.opacity(0.15)).aspectRatio(16.0 / 9.0, contentMode: .fit)
                            .overlay(ProgressView().controlSize(.small))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(selected ? Color.accentColor : Color.clear, lineWidth: 3))
                HStack(spacing: 4) {
                    Text(preset.name).font(.callout).lineLimit(1)
                    if !preset.builtIn { Image(systemName: "person.fill").font(.caption2).foregroundStyle(.secondary) }
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Fade to this") { e.take(preset) }
            Button("Cut to this") { e.take(preset, seconds: 0) }
            Button("Add as a cue") { e.addCue(Cue(name: preset.name, presetID: preset.id, seconds: e.transitionSeconds)) }
            if !preset.builtIn {
                Divider()
                Button("Delete preset", role: .destructive) { e.deletePreset(preset.id) }
            }
        }
    }
}

struct LookView: View {
    @EnvironmentObject var e: Engine
    @State private var newName = ""

    var body: some View {
        let t = e.target
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(t.engine.name).font(.title3.bold())
                if let pid = t.presetID, let p = e.show.presets.first(where: { $0.id == pid }) {
                    Text("· \(p.name)").font(.title3).foregroundStyle(.secondary)
                } else {
                    Text("· edited").font(.title3).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Text("Changes go live immediately. Audio adds movement on top (see Audio → Scene).")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(t.engine.params, id: \.self) { p in
                        GridRow {
                            Text(p.label).frame(width: 120, alignment: .leading)
                            Slider(value: Binding(get: { Double(e.target.params[p]) }, set: { e.set(p, Float($0)) }),
                                   in: Double(p.range.lowerBound)...Double(p.range.upperBound))
                            Text(ParamFormat.value(p, t.params[p])).font(.callout.monospacedDigit()).frame(width: 64, alignment: .trailing)
                        }
                    }
                }
                .padding(.vertical, 4)
                if t.engine.params.contains(.season) {
                    HStack {
                        Text("Season").frame(width: 120, alignment: .leading)
                        ForEach(0..<4, id: \.self) { s in
                            Button(ParamFormat.seasonNames[s]) { e.perform(.param(.season, Float(s), seconds: e.transitionSeconds)) }
                        }
                        Text("fades over \(ParamFormat.seconds(e.transitionSeconds))").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.top, 6)
                }
            }
            Divider()
            HStack {
                TextField("New preset name", text: $newName).frame(maxWidth: 240)
                Button("Save as preset") { e.savePreset(name: newName); newName = "" }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                Spacer()
                Button("Add as cue") { e.addCueFromScreen() }
            }
        }
    }
}
