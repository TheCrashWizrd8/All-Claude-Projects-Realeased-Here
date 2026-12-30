import SwiftUI
import VistaCore

struct AudioSourcesView: View {
    @EnvironmentObject var e: Engine
    @State private var devices: [AudioDeviceInfo] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Audio sources").font(.title3.bold())
                Spacer()
                Menu {
                    Button("Audio input (desk, USB interface, Dante adapter, mic)") {
                        let d = devices.first
                        add(AudioSourceConfig(name: d?.name ?? "Audio input", kind: .device, deviceUID: d?.uid ?? ""))
                    }
                    Button("ProPresenter playback") { add(AudioSourceConfig(name: "ProPresenter", kind: .processTap, deviceUID: "propresenter")) }
                    Button("Demo beat (for testing)") { add(AudioSourceConfig(name: "Demo beat", kind: .demo)) }
                } label: { Label("Add source", systemImage: "plus") }
                .fixedSize()
                Button { devices = AudioDevices.inputs() } label: { Image(systemName: "arrow.clockwise") }.help("Look for audio devices again")
            }
            Text("Vista listens to every enabled source at once. Each one is measured separately (level, bass, mids, treble, beats). Audio → Scene decides what each one moves. Vista never changes or passes on the sound: it only listens.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(e.show.sources) { s in
                        SourceCard(source: s, devices: devices,
                                   update: { new in replace(new) },
                                   remove: { e.setSources(e.show.sources.filter { $0.id != s.id }) })
                    }
                    if e.show.sources.isEmpty {
                        Text("No audio sources. The scene still moves on its own, just not with the music.")
                            .foregroundStyle(.secondary).padding()
                    }
                }
            }
            DisclosureGroup("Dante and other connections") {
                Text("""
                Dante: use a Dante-to-USB adapter (such as an AVIO USB) or an audio interface with Dante. It appears here as a normal audio input with no driver. Dante Virtual Soundcard also works but is a second app for IT to approve.
                Desk: a USB cable from the desk (or its USB card) shows up as an input with many channels; pick the channels that carry the band or a matrix mix.
                ProPresenter playback: captures ProPresenter's own sound (videos, tracks) directly. macOS asks once for "Screen & System Audio Recording" permission.
                """).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { devices = AudioDevices.inputs() }
    }

    private func add(_ s: AudioSourceConfig) { e.setSources(e.show.sources + [s]) }
    private func replace(_ s: AudioSourceConfig) {
        e.setSources(e.show.sources.map { $0.id == s.id ? s : $0 })
    }
}

struct SourceCard: View {
    @EnvironmentObject var e: Engine
    let source: AudioSourceConfig
    let devices: [AudioDeviceInfo]
    let update: (AudioSourceConfig) -> Void
    let remove: () -> Void

    var body: some View {
        let status = e.audioStatus[source.id] ?? .off
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("", isOn: bind(\.enabled)).labelsHidden().toggleStyle(.switch).controlSize(.small)
                TextField("Name", text: bind(\.name)).textFieldStyle(.plain).font(.headline).frame(maxWidth: 220)
                Text(kindName).font(.caption).foregroundStyle(.secondary)
                Spacer()
                StatusDot(m: e.meters, id: source.id, status: status, enabled: source.enabled)
                Button(role: .destructive) { remove() } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
            }
            if source.enabled, !status.ok, status != .off {
                Text(status.text).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            switch source.kind {
            case .device:
                HStack {
                    Picker("Input", selection: bind(\.deviceUID)) {
                        if !devices.contains(where: { $0.uid == source.deviceUID }) {
                            Text(source.deviceUID.isEmpty ? "Choose…" : "Not connected").tag(source.deviceUID)
                        }
                        ForEach(devices) { d in Text("\(d.name) (\(d.inputChannels) ch)").tag(d.uid) }
                    }
                    .frame(maxWidth: 320)
                    TextField("Channels", text: Binding(get: { source.channels.map(String.init).joined(separator: ", ") },
                                                        set: { t in var s = source; s.channels = Self.channels(t); update(s) }),
                              prompt: Text("all"))
                        .frame(width: 110)
                        .help("Which channels to listen to, e.g. 1, 2 or 17-18. Leave blank for all.")
                }
            case .processTap:
                HStack {
                    Text("App").foregroundStyle(.secondary)
                    TextField("App name", text: bind(\.deviceUID)).frame(width: 180)
                    Text("Matches the app's name, e.g. propresenter").font(.caption).foregroundStyle(.secondary)
                }
            case .demo:
                HStack {
                    Text("Tempo").foregroundStyle(.secondary)
                    Slider(value: Binding(get: { Double(source.demoBPM) }, set: { v in var s = source; s.demoBPM = Float(v.rounded()); update(s) }), in: 60...160)
                        .frame(width: 200)
                    Text("\(Int(source.demoBPM)) BPM").font(.caption.monospacedDigit())
                }
            }
            SourceMeterRow(m: e.meters, id: source.id)
            HStack(spacing: 14) {
                SliderField(label: "Trim", value: bind(\.gainDB), range: -24...24, format: { String(format: "%+.0f dB", $0) })
                SliderField(label: "Silence below", value: bind(\.gateDB), range: -80...(-20), format: { String(format: "%.0f dB", $0) })
                SliderField(label: "Beat sensitivity", value: bind(\.beatSensitivity), range: 0...1, format: { "\(Int($0 * 100))%" })
                Toggle("Auto level", isOn: bind(\.autoRange)).help("Adapts to how loud this source usually is, so quiet and loud services both move the scene.")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
        .opacity(source.enabled ? 1 : 0.6)
    }

    var kindName: String {
        switch source.kind {
        case .device: return "Audio input"
        case .processTap: return "App playback"
        case .demo: return "Test signal"
        }
    }

    func bind<T>(_ kp: WritableKeyPath<AudioSourceConfig, T>) -> Binding<T> {
        Binding(get: { source[keyPath: kp] }, set: { v in var s = source; s[keyPath: kp] = v; update(s) })
    }

    /// "1, 2, 17-18" → [1, 2, 17, 18]
    static func channels(_ text: String) -> [Int] {
        var out: [Int] = []
        for part in text.split(whereSeparator: { $0 == "," || $0 == " " }) {
            let r = part.split(separator: "-").compactMap { Int($0) }
            if r.count == 2, r[0] <= r[1], r[1] - r[0] < 64 { out += Array(r[0]...r[1]) } else if r.count == 1 { out.append(r[0]) }
        }
        return Array(Set(out.filter { $0 > 0 && $0 <= 256 })).sorted()
    }
}

struct SourceMeterRow: View {
    @ObservedObject var m: Meters
    let id: String
    var body: some View {
        let f = m.audio[id] ?? AudioFeatures()
        HStack(spacing: 14) {
            LabeledMeter(label: "Level", value: f.level)
            LabeledMeter(label: "Bass", value: f.bass, color: .orange)
            LabeledMeter(label: "Mids", value: f.mid, color: .yellow)
            LabeledMeter(label: "Treble", value: f.treble, color: .cyan)
            VStack(spacing: 2) {
                Circle().fill(Color.pink.opacity(Double(0.15 + 0.85 * f.beat))).frame(width: 14, height: 14)
                Text(f.bpm > 0 ? "\(Int(f.bpm.rounded()))" : "beat").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

struct RouteMeter: View {
    @ObservedObject var m: Meters
    let id: String
    var body: some View { MiniMeter(value: m.mod[id] ?? 0, color: .purple).frame(width: 60, height: 6) }
}

struct StatusDot: View {
    @ObservedObject var m: Meters
    let id: String
    let status: AudioHub.Status
    let enabled: Bool
    var body: some View {
        let active = m.audio[id]?.active ?? false
        let (c, t): (Color, String) = {
            if !enabled { return (.secondary, "Off") }
            switch status {
            case .listening: return active ? (.green, "Hearing sound") : (.secondary, "Silent")
            case .waiting: return (.orange, "Waiting")
            case .failed: return (.red, "Problem")
            case .off: return (.secondary, "Starting…")
            }
        }()
        HStack(spacing: 4) { Circle().fill(c).frame(width: 8, height: 8); Text(t).font(.caption) }
    }
}

struct LabeledMeter: View {
    let label: String
    let value: Float
    var color: Color = .green
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            MiniMeter(value: value, color: color).frame(width: 90, height: 6)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct SliderField: View {
    let label: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let format: (Float) -> String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text(label).font(.caption).foregroundStyle(.secondary); Spacer(); Text(format(value)).font(.caption.monospacedDigit()) }
            Slider(value: Binding(get: { Double(value) }, set: { value = Float($0) }), in: Double(range.lowerBound)...Double(range.upperBound))
        }
        .frame(width: 150)
    }
}

// MARK: Audio → Scene (modulation matrix)

struct ModulationView: View {
    @EnvironmentObject var e: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Audio → Scene").font(.title3.bold())
                Spacer()
                Button("Restore defaults") { e.setRoutes(ModRoute.defaults) }
                Button { e.setRoutes(e.show.routes + [ModRoute(feature: .bass, target: .wind, amount: 0.3)]) } label: { Label("Add link", systemImage: "plus") }
            }
            Text("Each line links something in the sound to a setting in the scene. Amount is how far it can push that setting (negative pushes it down). Rise and fall times smooth it, so the forest sways rather than flickers. Reactivity at the top scales everything.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 6) {
                    HStack {
                        Text("").frame(width: 24)
                        Text("Listen to").frame(width: 150, alignment: .leading)
                        Text("Sound").frame(width: 100, alignment: .leading)
                        Text("Moves").frame(width: 130, alignment: .leading)
                        Text("Amount").frame(width: 150, alignment: .leading)
                        Text("Rise / fall").frame(width: 130, alignment: .leading)
                        Text("Now").frame(width: 60, alignment: .leading)
                        Spacer()
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    ForEach(e.show.routes) { r in
                        RouteRow(route: r, update: { new in e.setRoutes(e.show.routes.map { $0.id == new.id ? new : $0 }) },
                                 remove: { e.setRoutes(e.show.routes.filter { $0.id != r.id }) })
                    }
                }
            }
            let unused = e.show.routes.filter { $0.enabled && !e.target.engine.params.contains($0.target) }
            if !unused.isEmpty {
                Text("The \(e.target.engine.name) scene doesn't use: \(Set(unused.map(\.target.label)).sorted().joined(separator: ", ")). Those links do nothing until you switch to a scene that does.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct RouteRow: View {
    @EnvironmentObject var e: Engine
    let route: ModRoute
    let update: (ModRoute) -> Void
    let remove: () -> Void

    var body: some View {
        HStack {
            Toggle("", isOn: bind(\.enabled)).labelsHidden().frame(width: 24)
            Picker("", selection: bind(\.sourceID)) {
                Text("Loudest source").tag(ModRoute.allSources)
                ForEach(e.show.sources) { s in Text(s.name).tag(s.id) }
                if route.sourceID != ModRoute.allSources && !e.show.sources.contains(where: { $0.id == route.sourceID }) {
                    Text("Removed source").tag(route.sourceID)
                }
            }.labelsHidden().frame(width: 150)
            Picker("", selection: bind(\.feature)) {
                ForEach(AudioFeature.allCases, id: \.self) { f in Text(f.label).tag(f) }
            }.labelsHidden().frame(width: 100)
            Picker("", selection: bind(\.target)) {
                ForEach(ParamID.allCases, id: \.self) { p in Text(p.label).tag(p) }
            }.labelsHidden().frame(width: 130)
            Slider(value: Binding(get: { Double(route.amount) }, set: { v in var r = route; r.amount = Float(v); update(r) }), in: -1...1)
                .frame(width: 110)
            Text(String(format: "%+.0f%%", route.amount * 100)).font(.caption.monospacedDigit()).frame(width: 40)
            TextField("", value: bind(\.attack), format: .number.precision(.fractionLength(0...2))).frame(width: 50)
            TextField("", value: bind(\.release), format: .number.precision(.fractionLength(0...2))).frame(width: 50)
            Text("s").foregroundStyle(.secondary)
            RouteMeter(m: e.meters, id: route.id)
            Spacer()
            Button(role: .destructive) { remove() } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
        }
        .opacity(route.enabled ? 1 : 0.5)
    }

    func bind<T>(_ kp: WritableKeyPath<ModRoute, T>) -> Binding<T> {
        Binding(get: { route[keyPath: kp] }, set: { v in var r = route; r[keyPath: kp] = v; update(r) })
    }
}
