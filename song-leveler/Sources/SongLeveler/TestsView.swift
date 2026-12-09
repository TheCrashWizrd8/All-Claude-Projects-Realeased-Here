import SwiftUI
import AudioIO

/// Settings → Setup & tests: a checklist, plus the three hands-on tests that used to be separate command-line tools.
struct TestsTab: View {
    @EnvironmentObject var m: LevelerModel
    @ObservedObject var d: DiagnosticsModel
    @State private var pairChoice = -1            // -1 = every pair in turn
    init(d: DiagnosticsModel) { self.d = d }

    var body: some View {
        Form {
            Section("Checklist") {
                ForEach(items, id: \.text) { item in
                    Label { Text(item.text).font(.callout).fixedSize(horizontal: false, vertical: true) }
                        icon: { Image(systemName: item.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(item.ok ? Color.green : Color.orange) }
                }
                HStack { Button("Refresh devices") { m.refreshDevices() }; Spacer() }
            }

            Section("Test 1: is the audio interface connected?") {
                Text("Looks at the USB connection and reports the model and firmware. Read-only: it changes nothing on the interface.").font(.caption).foregroundStyle(.secondary)
                HStack { Button("Check interface") { d.checkInterface() }.disabled(d.interfaceBusy); Spacer() }
                if !d.interfaceSummary.isEmpty { Text(d.interfaceSummary).font(.callout) }
                if !d.interfaceLines.isEmpty {
                    Text(d.interfaceLines.joined(separator: "\n")).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
            }

            Section("Test 2: where does each output go?") {
                Text("Plays a quiet tone, one pair of outputs at a time. Turn down the M32 channels first, then watch which channel's meter moves. Leveled should arrive on \(m.m32Main), backup on \(m.m32Backup), and nothing else should move.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Picker("Play", selection: $pairChoice) {
                        Text("Every pair, one after another").tag(-1)
                        ForEach(0..<m.outputPairCount, id: \.self) { Text("Outputs \($0 * 2 + 1)–\($0 * 2 + 2)").tag($0) }
                    }.frame(maxWidth: 320)
                    Button(d.toneBusy ? "Stop" : "Play tone") {
                        if d.toneBusy { d.stopTones() }
                        else if let o = m.selectedOutput { d.playTones(on: o, pairs: pairChoice < 0 ? Array(0..<m.outputPairCount) : [pairChoice]) }
                    }.disabled(m.running || m.selectedOutput == nil)
                    Spacer()
                }
                if m.running { Text("Stop the leveler first (the Stop button in the main window), so the tone isn't mixed with the music.").font(.caption).foregroundStyle(.orange) }
                if !d.toneStatus.isEmpty { Text(d.toneStatus).font(.callout).fixedSize(horizontal: false, vertical: true) }
            }

            Section("Test 3: can the app hear ProPresenter?") {
                Text("Start a song in ProPresenter first. The app listens for a few seconds and tells you whether audio arrived. macOS may ask once to allow audio capture: choose Allow.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Test capture") { if let o = m.selectedOutput { d.testCapture(clockUID: o.uid) } }.disabled(d.captureBusy || m.selectedOutput == nil)
                    if d.captureBusy { ProgressView().controlSize(.small) }
                    Spacer()
                }
                if !d.captureStatus.isEmpty {
                    Label(d.captureStatus, systemImage: d.captureOK == true ? "checkmark.circle.fill" : d.captureOK == false ? "exclamationmark.triangle.fill" : "ellipsis.circle")
                        .font(.callout).foregroundStyle(d.captureOK == true ? Color.green : d.captureOK == false ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }.formStyle(.grouped)
    }

    private struct Item { let text: String; let ok: Bool }
    private var items: [Item] {
        var r: [Item] = []
        if let i = m.selectedInput { r.append(Item(text: "Input: \(i.name)", ok: true)) }
        else { r.append(Item(text: "No input chosen. Pick one on the main window (macOS 14.2+ can capture ProPresenter directly).", ok: false)) }
        if let o = m.selectedOutput {
            r.append(Item(text: "Output: \(o.name), \(o.outputChannels) outputs", ok: true))
            r.append(Item(text: o.outputChannels >= 4 ? "The interface has a second pair of outputs for the backup route." : "Only \(o.outputChannels) outputs: there is no separate pair for the backup route.", ok: o.outputChannels >= 4))
            r.append(Item(text: o.sampleRate == 48_000 ? "Interface is at 48 kHz." : "Interface is at \(Int(o.sampleRate)) Hz. Set it to 48000 in Audio MIDI Setup.", ok: o.sampleRate == 48_000))
        } else { r.append(Item(text: "No output interface found. Is it plugged in and switched on?", ok: false)) }
        r.append(Item(text: m.m32Problem == nil ? "Mixer details look valid (M32 \(m.m32IP))." : "Mixer: \(m.m32Problem!)", ok: m.m32Problem == nil))
        return r
    }
}
