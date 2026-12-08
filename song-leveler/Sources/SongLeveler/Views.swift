import SwiftUI
import AudioIO
import LevelerCore

struct MainView: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 16) {
                Circle().fill(m.statusColor).frame(width: 56, height: 56)
                VStack(alignment: .leading) {
                    Text(m.statusText).font(.largeTitle.bold())
                    if let msg = m.message, m.running { Text(msg).font(.callout).foregroundStyle(.orange) }
                }
                Spacer()
                Button(m.running ? "Stop" : "Start") { m.running ? m.stop() : m.start() }
                Button(m.settings.bypass ? "Enable leveler" : "BYPASS") { m.toggleBypass() }
                    .keyboardShortcut("b", modifiers: [])
                    .controlSize(.large).buttonStyle(.borderedProminent).tint(m.settings.bypass ? .green : .orange)
            }
            GroupBox("Meters") {
                VStack(spacing: 8) {
                    MeterRow(label: "Input peak", value: Double(m.meters.inputPeak).dB, range: -60...0)
                    MeterRow(label: "Output peak", value: Double(m.meters.outputPeak).dB, range: -60...0)
                    MeterRow(label: "Short-term LUFS", value: m.meters.shortTermLUFS, range: -50...(-5), target: m.settings.targetLUFS)
                    MeterRow(label: "Gain applied", value: m.meters.gainDB, range: -12...9, centered: true)
                    MeterRow(label: "Limiter", value: -m.meters.limiterReductionDB, range: -12...0)
                }.padding(4)
            }
            if let n = m.nowPlaying { Text("♪ \(n)").font(.callout).frame(maxWidth: .infinity, alignment: .leading) }
            GroupBox("Leveler") {
                Form {
                    Slider(value: $m.settings.targetLUFS, in: -30...(-10), step: 0.5) { Text("Target \(m.settings.targetLUFS, specifier: "%.1f") LUFS") }
                    Picker("Speed", selection: $m.settings.speed) { ForEach(SpeedPreset.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    Slider(value: $m.settings.maxBoostDB, in: 0...18, step: 1) { Text("Max boost +\(Int(m.settings.maxBoostDB)) dB") }
                    Slider(value: $m.settings.maxCutDB, in: 0...24, step: 1) { Text("Max cut −\(Int(m.settings.maxCutDB)) dB") }
                }.padding(4)
            }
            Spacer()
        }.padding(20)
    }
}

extension Double { var dB: Double { self > 1e-6 ? 20 * log10(self) : -120 } }

struct MeterRow: View {
    let label: String, value: Double, range: ClosedRange<Double>
    var target: Double? = nil
    var centered = false
    var body: some View {
        HStack {
            Text(label).frame(width: 130, alignment: .leading)
            GeometryReader { g in
                let f = { (v: Double) in CGFloat((min(max(v, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)) * g.size.width }
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(.quaternary)
                    if centered { Rectangle().fill(.tint).frame(width: abs(f(value) - f(0)), height: g.size.height).offset(x: min(f(0), f(value))) }
                    else { RoundedRectangle(cornerRadius: 3).fill(.tint).frame(width: f(value)) }
                    if let t = target { Rectangle().fill(.red).frame(width: 2).offset(x: f(t)) }
                }
            }.frame(height: 14)
            Text(String(format: "%.1f", value)).monospacedDigit().frame(width: 52, alignment: .trailing)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        Form {
            Picker("Input (BlackHole)", selection: $m.inputID) { ForEach(m.inputs) { Text($0.name).tag(Optional($0.id)) } }
            Picker("Output (interface)", selection: $m.outputID) { ForEach(m.outputs) { Text($0.name).tag(Optional($0.id)) } }
            Picker("Output channels", selection: $m.outputChannelOffset) { ForEach(0..<8, id: \.self) { Text("\($0 * 2 + 1)–\($0 * 2 + 2)").tag($0 * 2) } }
            Picker("Buffer", selection: $m.bufferFrames) { ForEach([64, 128, 256] as [UInt32], id: \.self) { Text("\($0) samples (\(Double($0) / 48 + Double(m.processor.latencySamples) / 48, specifier: "%.1f") ms + limiter)").tag($0) } }
            Section("Safety") {
                Slider(value: $m.settings.gateLUFS, in: -60...(-30)) { Text("Silence gate \(Int(m.settings.gateLUFS)) LUFS") }
                Slider(value: $m.settings.limiterCeilingDB, in: -6...0, step: 0.5) { Text("Limiter ceiling \(m.settings.limiterCeilingDB, specifier: "%.1f") dBTP") }
                Slider(value: $m.settings.inputTrimDB, in: -12...12, step: 0.5) { Text("Input trim \(m.settings.inputTrimDB, specifier: "%.1f") dB") }
                Slider(value: $m.settings.outputTrimDB, in: -12...12, step: 0.5) { Text("Output trim \(m.settings.outputTrimDB, specifier: "%.1f") dB") }
            }
            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(get: { m.launchAtLogin }, set: { m.setLaunchAtLogin($0) }))
                Text("Bypass hotkey: Control-Option-Command-B. Log: ~/Library/Logs/SongLeveler/app.log").font(.caption).foregroundStyle(.secondary)
            }
            PresetsSection()
            LibrarySection()
            Section("Failover") { Button("Start watchdog") { m.startWatchdog() }; Text("The watchdog is a separate app process that takes over if this one fails. Turn it on there.").font(.caption).foregroundStyle(.secondary) }
            Section("Updates") { UpdateRow() }
            Button("Refresh devices") { m.refreshDevices() }
        }.padding(20).frame(width: 520)
    }
}

struct MenuBarView: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        Text("\(m.statusText) · gain \(m.meters.gainDB, specifier: "%+.1f") dB")
        Button(m.settings.bypass ? "Enable leveler" : "Bypass") { m.toggleBypass() }
        Button("Open window") { NSApp.activate(ignoringOtherApps: true) }
        Divider()
        Button("Quit…") { m.confirmQuit() }
    }
}

struct PresetsSection: View {
    @EnvironmentObject var m: LevelerModel
    @State private var name = ""
    var body: some View {
        Section("Presets") {
            ForEach(m.presets) { p in
                HStack { Text(p.name); Spacer(); Button("Recall") { m.recall(p) }; Button("Delete") { m.deletePreset(p) } }
            }
            HStack { TextField("Name (e.g. Sunday service)", text: $name); Button("Save current") { m.savePreset(named: name); name = "" } }
        }
    }
}

struct LibrarySection: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        Section("ProPresenter library") {
            Text("Pre-measures your song files so each song starts at the right level from its first second.").font(.caption).foregroundStyle(.secondary)
            ForEach(m.libraryFolders, id: \.self) { f in
                HStack { Text(f).lineLimit(1).truncationMode(.middle); Spacer(); Button("Remove") { m.removeLibraryFolder(f) } }
            }
            HStack {
                Button("Add folder…") {
                    let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = true
                    if p.runModal() == .OK { p.urls.forEach { m.addLibraryFolder($0) } }
                }
                Button(m.scanning ? "Cancel scan" : "Scan now") { m.scanning ? m.cancelLibraryScan() : m.scanLibrary() }.disabled(m.libraryFolders.isEmpty && !m.scanning)
            }
            if !m.scanText.isEmpty { Text(m.scanText).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if let n = m.nowPlaying { Text("Now playing: \(n)").font(.caption) }
            Divider()
            Toggle("Follow ProPresenter", isOn: Binding(get: { m.ppLinkOn }, set: { m.setPPLink($0) }))
            HStack {
                TextField("Host", text: $m.ppHost)
                TextField("API port", value: $m.ppPort, format: .number.grouping(.never))
                Button("Test") { m.testPPConnection() }
            }
            Text(m.ppStatus).font(.caption).foregroundStyle(.secondary).lineLimit(3)
        }
    }
}
