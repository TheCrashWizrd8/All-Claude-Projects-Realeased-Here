import AudioIO
import SwiftUI
import WatchdogKit

@main
struct WatchdogApp: App {
    @StateObject private var m = WatchdogModel()
    var body: some Scene {
        WindowGroup("Song Leveler Watchdog") {
            WatchdogView().environmentObject(m).frame(minWidth: 540, minHeight: 600)
                .onAppear { Snapshot.run(model: m); if CommandLine.arguments.contains("--autostart") { m.autostartIfWasOn() } }
        }
        MenuBarExtra {
            Text(m.status)
            Toggle("Failover ON", isOn: Binding(get: { m.armed }, set: { m.setArmed($0) }))
            Button("Return to leveler") { m.returnToLeveler() }.disabled(!m.failedOver)
        } label: {
            Image(systemName: m.failedOver ? "exclamationmark.shield.fill" : (m.armed ? "shield.lefthalf.filled" : "shield.slash"))
                .foregroundStyle(m.failedOver ? .red : (m.armed ? .green : .gray))
        }
    }
}

/// A status light. Grey while the watchdog is off, so "off" never looks like a fault.
struct Light: View {
    let state: State
    let label: String, detail: String
    enum State { case off, good, warn }
    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(state == .good ? Color.green : (state == .warn ? Color.orange : Color.gray.opacity(0.5))).frame(width: 16, height: 16)
            Text(label).bold()
            Text(detail).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
}

struct WatchdogView: View {
    @EnvironmentObject var m: WatchdogModel
    @State private var devices: [AudioDeviceInfo] = AudioDevices.all()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: Binding(get: { m.armed }, set: { m.setArmed($0) })) {
                Text(m.armed ? "Failover ON" : "Failover OFF").font(.title.bold())
            }.toggleStyle(.switch).tint(.green)

            Text(m.status).font(.title3.bold()).foregroundStyle(m.failedOver ? .red : .primary)
            if !m.armed {
                Text("OFF means fully inert: no audio stream is open, nothing is sent to the M32, and no process is ever stopped.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Light(state: !m.armed ? .off : (m.heartbeatOK ? .good : .warn), label: "App heartbeat", detail: m.armed ? m.heartbeatDetail : "off")
            Light(state: !m.armed ? .off : (m.streamReady ? .good : .warn), label: "Passthrough stream", detail: m.armed ? (m.streamReady ? "ready" : "not running") : "off")
            Light(state: !m.armed ? .off : (m.m32Linked ? .good : .warn), label: "M32 link", detail: m.armed ? (m.m32Linked ? "replying" : "no reply") : "off")

            HStack {
                Button("Return to leveler") { m.returnToLeveler() }.disabled(!m.failedOver)
                Button("Simulate crash") { m.simulateCrash() }.disabled(!m.armed)
                Text("Simulate crash force-quits the leveler, for rehearsal.").font(.caption).foregroundStyle(.secondary)
            }

            GroupBox("Setup") {
                VStack(alignment: .leading, spacing: 8) {
                    field("M32 IP", text: m.binding(\.m32IP), prompt: "192.168.1.50")
                    field("Leveled channels", text: m.binding(\.mainChannels), prompt: "3,4")
                    field("Backup channels", text: m.binding(\.backupChannels), prompt: "5,6")
                    LabeledContent("Input device") {
                        Picker("Input device", selection: m.binding(\.inputName)) {
                            Text("Choose…").tag("")
                            ForEach(devices.filter { $0.inputChannels >= 2 }) { Text($0.name).tag($0.name) }
                            if !m.inputName.isEmpty && !devices.contains(where: { $0.name == m.inputName }) { Text("\(m.inputName) (not connected)").tag(m.inputName) }
                        }.labelsHidden().frame(maxWidth: 300)
                    }
                    LabeledContent("Output device") {
                        Picker("Output device", selection: m.binding(\.outputName)) {
                            Text("Choose…").tag("")
                            ForEach(devices.filter { $0.outputChannels >= 2 }) { Text($0.name).tag($0.name) }
                            if !m.outputName.isEmpty && !devices.contains(where: { $0.name == m.outputName }) { Text("\(m.outputName) (not connected)").tag(m.outputName) }
                        }.labelsHidden().frame(maxWidth: 300)
                    }
                    LabeledContent("Output channels") {
                        Picker("Output channels", selection: m.binding(\.outputOffset)) {
                            ForEach(0..<8, id: \.self) { Text("\($0 * 2 + 1)–\($0 * 2 + 2)").tag($0 * 2) }
                        }.labelsHidden().frame(maxWidth: 120)
                    }
                    HStack { Button("Refresh devices") { devices = AudioDevices.all() }; Spacer() }
                    if let p = SharedConfig.validate(ip: m.m32IP, main: m.mainChannels, backup: m.backupChannels) {
                        Label(p, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(m.armed ? "Turn failover off to change these." : "These are shared with the leveler app's Settings, so you only set them once.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(6)
                .disabled(m.armed)                                // changing the desk address or channels while armed could mute the wrong channels
            }

            Text("Log").bold()
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if m.log.isEmpty { Text("Nothing logged yet.").foregroundStyle(.secondary) }
                    ForEach(Array(m.log.reversed().enumerated()), id: \.offset) { Text($0.element).font(.caption.monospaced()).textSelection(.enabled) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            .frame(height: 130)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
        }.padding(16)
    }
}

extension WatchdogView {
    func field(_ title: String, text: Binding<String>, prompt: String) -> some View {
        LabeledContent(title) { TextField(title, text: text, prompt: Text(prompt)).textFieldStyle(.roundedBorder).frame(maxWidth: 300) }
    }
}

extension WatchdogModel {
    func binding<T>(_ kp: ReferenceWritableKeyPath<WatchdogModel, T>) -> Binding<T> { Binding(get: { self[keyPath: kp] }, set: { self[keyPath: kp] = $0; self.objectWillChange.send() }) }
}
