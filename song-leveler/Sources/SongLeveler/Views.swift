import SwiftUI
import AudioIO
import LevelerCore

// MARK: main window

struct MainView: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Circle().fill(m.statusColor).frame(width: 52, height: 52)
                    .accessibilityLabel("Status: \(m.statusText)")
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.statusText).font(.largeTitle.bold())
                    if let n = m.nowPlaying { Text("♪ \(n)").font(.callout).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer()
                Button(m.running ? "Stop" : "Start") { m.running ? m.stop() : m.start() }
                    .controlSize(.large)
                Button(m.settings.bypass ? "Enable leveler" : "Bypass") { m.toggleBypass() }
                    .keyboardShortcut("b", modifiers: [])
                    .controlSize(.large).buttonStyle(.borderedProminent).tint(m.settings.bypass ? .green : .orange)
            }

            // Problems are shown whether or not audio is running (device missing, wrong sample rate, start failed...).
            if let msg = m.message {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem = m.m32Problem {
                Label("Failover not ready: \(problem) Fix it in Settings → Mixer & failover.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            GroupBox("Meters") {
                VStack(spacing: 8) {
                    MeterRow(label: "Input peak", value: Double(m.meters.inputPeak).dB, range: -60...0, text: dBText(Double(m.meters.inputPeak).dB))
                    MeterRow(label: "Output peak", value: Double(m.meters.outputPeak).dB, range: -60...0, text: dBText(Double(m.meters.outputPeak).dB))
                    MeterRow(label: "Short-term LUFS", value: m.meters.shortTermLUFS, range: -50...(-5), target: m.settings.targetLUFS, text: dBText(m.meters.shortTermLUFS))
                    MeterRow(label: "Gain applied", value: m.meters.gainDB, range: -12...9, centered: true, text: String(format: "%+.1f dB", m.meters.gainDB))
                    // Limiter: the bar grows as it reduces, so an idle limiter is an empty bar.
                    MeterRow(label: "Limiter reduction", value: m.meters.limiterReductionDB, range: 0...12, text: m.meters.limiterReductionDB < 0.05 ? "idle" : String(format: "−%.1f dB", m.meters.limiterReductionDB))
                }.padding(4)
            }

            GroupBox("Leveler") {
                VStack(alignment: .leading, spacing: 12) {
                    LabeledSlider(title: "Target loudness", value: $m.settings.targetLUFS, range: -30...(-10), step: 0.5, text: String(format: "%.1f LUFS", m.settings.targetLUFS))
                    HStack {
                        Text("Speed").frame(width: 130, alignment: .leading)
                        Picker("Speed", selection: $m.settings.speed) { ForEach(SpeedPreset.allCases) { Text($0.rawValue).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden()
                    }
                    LabeledSlider(title: "Maximum boost", value: $m.settings.maxBoostDB, range: 0...18, step: 1, text: "+\(Int(m.settings.maxBoostDB)) dB")
                    LabeledSlider(title: "Maximum cut", value: $m.settings.maxCutDB, range: 0...24, step: 1, text: "−\(Int(m.settings.maxCutDB)) dB")
                }.padding(4)
            }
            Spacer(minLength: 0)
        }.padding(20)
    }

    private func dBText(_ v: Double) -> String { v <= -119 ? "—" : String(format: "%.1f", v) }
}

extension Double { var dB: Double { self > 1e-6 ? 20 * log10(self) : -120 } }

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let text: String
    var body: some View {
        HStack {
            Text(title).frame(width: 130, alignment: .leading)
            Slider(value: $value, in: range).accessibilityLabel(title)          // continuous drag; the value is rounded below
                .onChange(of: value) { v in let r = (v / step).rounded() * step; if r != v { value = r } }
            Text(text).monospacedDigit().frame(width: 84, alignment: .trailing)
        }
    }
}

struct MeterRow: View {
    let label: String, value: Double, range: ClosedRange<Double>
    var target: Double? = nil
    var centered = false
    var text: String
    var body: some View {
        HStack {
            Text(label).frame(width: 130, alignment: .leading)
            GeometryReader { g in
                let f = { (v: Double) in CGFloat((min(max(v, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)) * g.size.width }
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(.quaternary)
                    if centered { Rectangle().fill(Color.accentColor).frame(width: abs(f(value) - f(0)), height: g.size.height).offset(x: min(f(0), f(value))) }
                    else { RoundedRectangle(cornerRadius: 3).fill(Color.accentColor).frame(width: f(value)) }
                    if let t = target { Rectangle().fill(.red).frame(width: 2).offset(x: f(t)) }
                }
            }.frame(height: 14)
            Text(text).monospacedDigit().frame(width: 72, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: settings (tabs)

struct SettingsView: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        TabView {
            AudioTab().tabItem { Label("Audio", systemImage: "hifispeaker") }
            SafetyTab().tabItem { Label("Leveler", systemImage: "slider.horizontal.3") }
            ProPresenterTab().tabItem { Label("ProPresenter", systemImage: "music.note.list") }
            MixerTab().tabItem { Label("Mixer & failover", systemImage: "shield.lefthalf.filled") }
            GeneralTab().tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 600, height: 470)
    }
}

private struct Note: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

struct AudioTab: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        Form {
            Section {
                Picker("Input", selection: $m.inputID) {
                    if m.inputs.isEmpty { Text("None found").tag(AudioDeviceInfo.ID?.none) }
                    ForEach(m.inputs) { Text($0.name).tag(Optional($0.id)) }
                }
                if m.inputs.isEmpty { Note("No input found. Direct capture needs macOS 14.2 or later; otherwise install BlackHole 2ch (needs an admin password) and set ProPresenter's audio output to it.") }
                if m.inputs.first(where: { $0.id == m.inputID })?.uid.hasPrefix(AudioDevices.tapUIDPrefix) == true {
                    Note("Direct capture copies ProPresenter's audio without any driver or admin password. Set ProPresenter's own audio output to the backup pair of the interface (for example outputs 3–4): it keeps playing there untouched, and the leveled copy goes out on the pair chosen below. The first time, macOS asks to allow audio capture: choose Allow.")
                }
                Picker("Output", selection: $m.outputID) {
                    if m.outputs.isEmpty { Text("None found").tag(AudioDeviceInfo.ID?.none) }
                    ForEach(m.outputs) { Text($0.name).tag(Optional($0.id)) }
                }
                Picker("Output channels", selection: $m.outputChannelOffset) {
                    ForEach(0..<8, id: \.self) { Text("\($0 * 2 + 1)–\($0 * 2 + 2)").tag($0 * 2) }
                }
                Note("The leveled feed goes to this pair of the interface's outputs. The backup feed (from ProPresenter, unleveled) uses a different pair.")
                Picker("Buffer size", selection: $m.bufferFrames) {
                    ForEach([64, 128, 256] as [UInt32], id: \.self) { Text("\($0) samples").tag($0) }
                }
                Note("Delay through the app: about \(String(format: "%.1f", Double(m.bufferFrames) / 48 + Double(m.processor.latencySamples) / 48)) ms. Changes apply the next time you press Start.")
            }
            Section("Trim") {
                LabeledSlider(title: "Input trim", value: $m.settings.inputTrimDB, range: -12...12, step: 0.5, text: String(format: "%+.1f dB", m.settings.inputTrimDB))
                LabeledSlider(title: "Output trim", value: $m.settings.outputTrimDB, range: -12...12, step: 0.5, text: String(format: "%+.1f dB", m.settings.outputTrimDB))
            }
            Section { Button("Refresh devices") { m.refreshDevices() } }
        }.formStyle(.grouped)
    }
}

struct SafetyTab: View {
    @EnvironmentObject var m: LevelerModel
    @State private var name = ""
    var body: some View {
        Form {
            Section("Safety") {
                LabeledSlider(title: "Silence gate", value: $m.settings.gateLUFS, range: -60...(-30), step: 1, text: "\(Int(m.settings.gateLUFS)) LUFS")
                Note("Below this level the app holds its gain instead of boosting silence between songs.")
                LabeledSlider(title: "Limiter ceiling", value: $m.settings.limiterCeilingDB, range: -6...0, step: 0.5, text: String(format: "%.1f dBTP", m.settings.limiterCeilingDB))
            }
            Section("Presets") {
                if m.presets.isEmpty { Note("Save the current leveler settings under a name, such as \"Sunday service\" or \"Concert\".") }
                ForEach(m.presets) { p in
                    HStack { Text(p.name); Spacer(); Button("Recall") { m.recall(p) }; Button("Delete", role: .destructive) { m.deletePreset(p) } }
                }
                HStack {
                    TextField("Name", text: $name, prompt: Text("e.g. Sunday service")).textFieldStyle(.roundedBorder).onSubmit { save() }
                    Button("Save current") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Note("Recalling a preset never switches bypass on or off.")
            }
        }.formStyle(.grouped)
    }
    private func save() { m.savePreset(named: name); name = "" }
}

struct ProPresenterTab: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        Form {
            Section("Song library") {
                Note("Pre-measures your song files so each song starts at the right level from its first second.")
                if m.libraryFolders.isEmpty { Note("No folders yet. Add the folders ProPresenter plays its audio and video from.") }
                ForEach(m.libraryFolders, id: \.self) { f in
                    HStack { Text(f).lineLimit(1).truncationMode(.middle); Spacer(); Button("Remove") { m.removeLibraryFolder(f) } }
                }
                HStack {
                    Button("Add folder…") {
                        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = true
                        if p.runModal() == .OK { p.urls.forEach { m.addLibraryFolder($0) } }
                    }
                    Button(m.scanning ? "Cancel scan" : "Scan now") { m.scanning ? m.cancelLibraryScan() : m.scanLibrary() }
                        .disabled(m.libraryFolders.isEmpty && !m.scanning)
                }
                if !m.scanText.isEmpty { Note(m.scanText) }
            }
            Section("Follow ProPresenter") {
                Toggle("Apply each song's pre-measured gain when it starts", isOn: Binding(get: { m.ppLinkOn }, set: { m.setPPLink($0) }))
                TextField("Host", text: $m.ppHost, prompt: Text("127.0.0.1")).textFieldStyle(.roundedBorder).multilineTextAlignment(.leading)
                TextField("API port", text: Binding(get: { m.ppPort > 0 ? String(m.ppPort) : "" }, set: { m.ppPort = Int($0.filter(\.isNumber)) ?? 0 }), prompt: Text("from ProPresenter Settings → Network"))
                    .textFieldStyle(.roundedBorder).multilineTextAlignment(.leading)
                HStack { Button("Test connection") { m.testPPConnection() }; Spacer() }
                Note(m.ppStatus)
                Note("In ProPresenter: Settings → Network → enable the network API and note its port. This link only reads; it never changes anything in ProPresenter.")
            }
        }.formStyle(.grouped)
    }
}

struct MixerTab: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        Form {
            Section("Midas M32") {
                TextField("M32 IP address", text: $m.m32IP, prompt: Text("192.168.1.50")).textFieldStyle(.roundedBorder).multilineTextAlignment(.leading)
                TextField("Leveled channels", text: $m.m32Main, prompt: Text("3,4")).textFieldStyle(.roundedBorder).multilineTextAlignment(.leading)
                TextField("Backup channels", text: $m.m32Backup, prompt: Text("5,6")).textFieldStyle(.roundedBorder).multilineTextAlignment(.leading)
                if let p = m.m32Problem { Label(p, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                HStack { Button("Test connection") { m.testM32() }; Spacer() }
                if !m.m32Status.isEmpty { Note(m.m32Status) }
                Note("Leveled channels carry the app's output. Backup channels carry ProPresenter's direct, unleveled feed and stay muted until a failover. The test only asks the desk for its info; it never changes a mute.")
            }
            Section("Failover watchdog") {
                Button("Start watchdog") { m.startWatchdog() }
                Note("The watchdog is a separate program that takes over playback and switches the M32 to the backup pair if this app fails. It has its own on/off switch, off by default, and does nothing at all while off. It uses the settings on this page.")
            }
        }.formStyle(.grouped)
    }
}

struct GeneralTab: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(get: { m.launchAtLogin }, set: { m.setLaunchAtLogin($0) }))
                Note("Bypass hotkey: Control-Option-Command-B (works from any app).")
            }
            Section("Updates") { UpdateRow() }
            Section("Support") { Note("Event log: ~/Library/Logs/SongLeveler/app.log") }
        }.formStyle(.grouped)
    }
}

// MARK: menu bar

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
