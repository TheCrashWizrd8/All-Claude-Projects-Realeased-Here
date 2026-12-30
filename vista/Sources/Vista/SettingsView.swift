import AppKit
import SwiftUI
import VistaCore

struct SettingsView: View {
    @EnvironmentObject var e: Engine
    @State private var outputScreen = ""
    @State private var showingOutput = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                section("NDI output (for ProPresenter)") {
                    Toggle("Send NDI", isOn: out(\.ndiEnabled))
                    HStack {
                        Text("Source name")
                        TextField("Vista", text: out(\.ndiName)).frame(width: 200)
                        Text("Shows up in ProPresenter as “\(Host.current().localizedName ?? "This Mac") (\(e.show.output.ndiName))”")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Frame rate")
                        Picker("", selection: out(\.fps)) {
                            Text("25").tag(25); Text("30").tag(30); Text("50").tag(50); Text("60").tag(60)
                        }.labelsHidden().frame(width: 90)
                        Text("1920 × 1080. 30 is plenty for a slow background and keeps the iMac cool.").font(.caption).foregroundStyle(.secondary)
                    }
                    if case .unavailable(let why) = e.ndiState { Text(why).font(.callout).foregroundStyle(.red) }
                    Text("""
                    In ProPresenter: Settings → Inputs → Video Inputs → +, turn on “Show sources running on the local machine”, choose this source. Then use it as a background (live video) on a look or a Props/Media layer.
                    """).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text("NDI® is a registered trademark of Vizrt NDI AB. [ndi.video](https://ndi.video/)")
                        .font(.caption).foregroundStyle(.secondary)
                }

                section("Fullscreen output (optional)") {
                    Text("Shows the output on another display: a projector, a TV or a capture card. Not needed for ProPresenter.")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Picker("Display", selection: $outputScreen) {
                            Text("Choose…").tag("")
                            ForEach(NSScreen.screens, id: \.localizedName) { s in Text(s.localizedName).tag(s.localizedName) }
                        }.frame(width: 280)
                        if showingOutput {
                            Button("Close output") { OutputWindow.shared.hide(); showingOutput = false }
                        } else {
                            Button("Show output") {
                                if let s = NSScreen.screens.first(where: { $0.localizedName == outputScreen }) {
                                    OutputWindow.shared.show(on: s, engine: e); showingOutput = true
                                }
                            }.disabled(outputScreen.isEmpty)
                        }
                    }
                    if NSScreen.screens.count < 2 { Text("Only one display is connected; the output would cover this window.").font(.caption).foregroundStyle(.orange) }
                }

                section("Web remote (phone or tablet)") {
                    Toggle("Allow control from a browser on this network", isOn: ctl(\.webEnabled))
                    HStack {
                        Text("Port"); TextField("", value: ctl(\.webPort), format: .number.grouping(.never)).frame(width: 70)
                        Text(e.remote?.webStatus ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                    if e.show.control.webEnabled {
                        ForEach(RemoteControl.addresses(), id: \.self) { a in
                            let url = "http://\(a):\(e.show.control.webPort)/"
                            HStack {
                                Text(url).font(.body.monospaced()).textSelection(.enabled)
                                Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url, forType: .string) }
                                Button("Open") { NSWorkspace.shared.open(URL(string: url)!) }
                            }
                        }
                        Text("Anyone on the same network can open this page. No password, so keep it on the church's private network. macOS may ask to allow Local Network access.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                section("OSC (Companion, Stream Deck, lighting desks)") {
                    Toggle("Listen for OSC", isOn: ctl(\.oscEnabled))
                    HStack {
                        Text("UDP port"); TextField("", value: ctl(\.oscPort), format: .number.grouping(.never)).frame(width: 70)
                        Text(e.remote?.oscStatus ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                    Text("""
                    /vista/go · /vista/back · /vista/reset · /vista/cue 3 · /vista/preset "autumn-gold" 8 · /vista/param/season 2 20 · /vista/fader/wind 0.5 · /vista/blackout · /vista/freeze · /vista/reactivity 0.7 · /vista/transition 6
                    """).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }

                section("MIDI") {
                    Toggle("Listen to MIDI", isOn: ctl(\.midiEnabled))
                    Text(e.remote?.midiStatus ?? "").font(.caption).foregroundStyle(.secondary)
                    if !e.lastMIDI.isEmpty { Text("Last received: \(e.lastMIDI)").font(.caption.monospaced()) }
                    MIDIBindingsEditor()
                }

                section("Show") {
                    HStack {
                        Text("Name"); TextField("Show name", text: Binding(get: { e.show.name }, set: { e.renameShow($0) })).frame(width: 260)
                    }
                    HStack {
                        Button("New") { e.newShow() }
                        Button("Open…") { ShowFiles.open(e) }
                        Button("Save") { ShowFiles.save(e, as: false) }
                        Button("Save As…") { ShowFiles.save(e, as: true) }
                        Spacer()
                        if let u = e.showURL { Text(u.lastPathComponent).font(.caption).foregroundStyle(.secondary) }
                    }
                    Text("Everything is also saved automatically and comes back when Vista reopens.").font(.caption).foregroundStyle(.secondary)
                }

                section("Updates") { UpdateRow() }

                section("About") {
                    Text("Vista: live, music-reactive backgrounds. Made with Claude Code. Free to use; see the licence in the repository.")
                        .font(.callout)
                    Text("Uses the NDI® SDK. NDI® is a registered trademark of Vizrt NDI AB. [ndi.video](https://ndi.video/)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .frame(maxWidth: 760, alignment: .leading)
        }
        .onAppear { showingOutput = OutputWindow.shared.isShowing; outputScreen = OutputWindow.shared.screenName ?? outputScreen }
    }

    @ViewBuilder func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
    }

    func out<T>(_ kp: WritableKeyPath<OutputSettings, T>) -> Binding<T> {
        Binding(get: { e.show.output[keyPath: kp] }, set: { v in var o = e.show.output; o[keyPath: kp] = v; e.setOutput(o) })
    }
    func ctl<T>(_ kp: WritableKeyPath<ControlSettings, T>) -> Binding<T> {
        Binding(get: { e.show.control[keyPath: kp] }, set: { v in var c = e.show.control; c[keyPath: kp] = v; e.setControl(c) })
    }
}

struct MIDIBindingsEditor: View {
    @EnvironmentObject var e: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(e.show.control.midi) { b in
                HStack {
                    Picker("", selection: bind(b, \.kind)) {
                        Text("Note").tag(MIDIBinding.Kind.note); Text("Controller").tag(MIDIBinding.Kind.cc); Text("Program").tag(MIDIBinding.Kind.program)
                    }.labelsHidden().frame(width: 110)
                    if b.kind != .program {
                        TextField("", value: bind(b, \.number), format: .number).frame(width: 46)
                    } else {
                        Text("any").foregroundStyle(.secondary).frame(width: 46)
                    }
                    Picker("", selection: bind(b, \.channel)) {
                        Text("Any channel").tag(0)
                        ForEach(1...16, id: \.self) { Text("Channel \($0)").tag($0) }
                    }.labelsHidden().frame(width: 120)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    TextField("/vista/go", text: bind(b, \.address)).frame(width: 170).font(.body.monospaced())
                    TextField("argument", text: bind(b, \.argument)).frame(width: 110)
                    Button(e.learnMIDI == b.id ? "Waiting…" : "Learn") { e.learnMIDI = e.learnMIDI == b.id ? nil : b.id }
                        .help("Press a key or move a control on your MIDI device to set this")
                    Button(role: .destructive) { var c = e.show.control; c.midi.removeAll { $0.id == b.id }; e.setControl(c) } label: {
                        Image(systemName: "minus.circle")
                    }.buttonStyle(.borderless)
                }
            }
            HStack {
                Button("Add MIDI trigger") { var c = e.show.control; c.midi.append(MIDIBinding(kind: .note, number: 60, address: "/vista/go")); e.setControl(c) }
                Button("Restore defaults") { var c = e.show.control; c.midi = MIDIBinding.defaults; e.setControl(c) }
            }
            Text("Program changes fire the cue with that number (program 0 = cue 1). Controllers send their value 0–1 to faders such as /vista/fader/wind or /vista/reactivity.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    func bind<T>(_ b: MIDIBinding, _ kp: WritableKeyPath<MIDIBinding, T>) -> Binding<T> {
        Binding(get: { e.show.control.midi.first { $0.id == b.id }?[keyPath: kp] ?? b[keyPath: kp] },
                set: { v in var c = e.show.control; if let i = c.midi.firstIndex(where: { $0.id == b.id }) { c.midi[i][keyPath: kp] = v; e.setControl(c) } })
    }
}
