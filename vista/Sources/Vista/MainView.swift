import SwiftUI
import VistaCore

struct MainView: View {
    @EnvironmentObject var e: Engine
    @State var tab: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            Divider()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    PreviewPanel()
                    CueListPanel()
                }
                .padding(12)
                .frame(width: 440)
                Divider()
                TabView(selection: $tab) {
                    PresetsView().tabItem { Text("Presets") }.tag(0)
                    LookView().tabItem { Text("Look") }.tag(1)
                    AudioSourcesView().tabItem { Text("Audio") }.tag(2)
                    ModulationView().tabItem { Text("Audio → Scene") }.tag(3)
                    SettingsView().tabItem { Text("Output & Control") }.tag(4)
                }
                .padding(12)
            }
            Divider()
            StatusBar(m: e.meters)
        }
    }
}

struct TopBar: View {
    @EnvironmentObject var e: Engine

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Vista").font(.headline)
                Text(e.show.name + (e.dirty && e.showURL != nil ? " — edited" : "")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 170, alignment: .leading)
            NDIPill()
            FPSLabel(m: e.meters, target: e.show.output.fps)
            Spacer()
            Toggle(isOn: Binding(get: { e.blackout }, set: { e.perform(.blackout($0)) })) { Text("Blackout") }
                .toggleStyle(.button).tint(.red)
                .help("Fade the output to black (B)")
            Toggle(isOn: Binding(get: { e.frozen }, set: { e.perform(.freeze($0)) })) { Text("Freeze") }
                .toggleStyle(.button)
                .help("Hold the picture still (F)")
            HStack(spacing: 6) {
                Image(systemName: "waveform").foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(e.show.reactivity) }, set: { e.setReactivity(Float($0)) }), in: 0...1)
                    .frame(width: 110)
                    .help("How much the music moves the scene")
            }
            HStack(spacing: 4) {
                Text("Fade").foregroundStyle(.secondary)
                TextField("", value: Binding(get: { e.transitionSeconds }, set: { e.setTransition(max(0, min(120, $0))) }), format: .number.precision(.fractionLength(0...1)))
                    .frame(width: 44).multilineTextAlignment(.trailing)
                Text("s").foregroundStyle(.secondary)
            }
            .help("Time for preset changes (0 = cut)")
            Button { e.back() } label: { Label("Back", systemImage: "backward.fill") }
                .help("Previous cue (Shift-Space)")
            Button { e.go() } label: {
                VStack(spacing: 0) {
                    Text("GO").font(.title2.bold())
                    Text(nextCueName).font(.caption2).lineLimit(1)
                }
                .frame(width: 150, height: 40)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .disabled(e.show.cueList.next == nil)
            .help("Fire the next cue (Space)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    var nextCueName: String {
        if let n = e.show.cueList.next { return "\(e.show.cueList.position + 2). \(n.name)" }
        return e.show.cueList.cues.isEmpty ? "No cues" : "End of list"
    }
}

struct NDIPill: View {
    @EnvironmentObject var e: Engine
    var body: some View {
        let (color, text): (Color, String) = {
            switch e.ndiState {
            case .off: return (.secondary, "NDI off")
            case .unavailable: return (.red, "NDI unavailable")
            case .sending(let n): return (.green, e.ndiConnections > 0 ? "NDI “\(n)” · \(e.ndiConnections) receiving" : "NDI “\(n)” · no receivers yet")
            }
        }()
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.caption).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(Color.secondary.opacity(0.12)))
        .help({ if case .unavailable(let why) = e.ndiState { return why } else { return "NDI output for ProPresenter" } }())
    }
}

struct PreviewPanel: View {
    @EnvironmentObject var e: Engine
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                PreviewView()
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                if e.blackout {
                    Text("BLACKOUT").font(.caption.bold()).padding(4).background(Color.red).foregroundStyle(.white).cornerRadius(4).padding(6)
                } else if e.frozen {
                    Text("FROZEN").font(.caption.bold()).padding(4).background(Color.blue).foregroundStyle(.white).cornerRadius(4).padding(6)
                }
            }
            HStack {
                Text(onAirName).font(.callout.weight(.medium)).lineLimit(1)
                Spacer()
                if e.transitioning { ProgressView(value: Double(e.progress)).frame(width: 120) }
            }
            if let err = e.renderError { Text(err).font(.caption).foregroundStyle(.red) }
        }
    }
    var onAirName: String {
        let t = e.target
        let preset = t.presetID.flatMap { id in e.show.presets.first { $0.id == id }?.name }
        let season = t.engine.params.contains(.season) ? " · \(ParamFormat.season(t.params[.season]))" : ""
        return (preset ?? "\(t.engine.name) (edited)") + season
    }
}

struct FPSLabel: View {
    @ObservedObject var m: Meters
    let target: Int
    var body: some View {
        Text(String(format: "%.0f fps", m.fps))
            .font(.caption.monospacedDigit())
            .foregroundStyle(m.fps < Double(target) * 0.85 && m.fps > 0 ? .orange : .secondary)
            .help("Frames Vista is drawing per second")
    }
}

struct StatusBar: View {
    @EnvironmentObject var e: Engine
    @ObservedObject var m: Meters
    var body: some View {
        HStack(spacing: 12) {
            ForEach(e.show.sources.filter(\.enabled)) { s in
                let f = m.audio[s.id] ?? AudioFeatures()
                HStack(spacing: 4) {
                    Circle().fill((e.audioStatus[s.id] ?? .off).ok ? (f.active ? Color.green : Color.secondary) : Color.orange).frame(width: 7, height: 7)
                    Text(s.name).font(.caption).lineLimit(1)
                    MiniMeter(value: f.level).frame(width: 40, height: 5)
                }
            }
            Spacer()
            Text(e.log.last ?? "Ready").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
    }
}

struct MiniMeter: View {
    var value: Float
    var color: Color = .green
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule().fill(color).frame(width: g.size.width * CGFloat(min(max(value, 0), 1)))
            }
        }
    }
}
