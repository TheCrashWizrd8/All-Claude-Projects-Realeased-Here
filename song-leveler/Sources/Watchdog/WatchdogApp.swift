import AudioIO
import SwiftUI

@main
struct WatchdogApp: App {
    @StateObject private var m = WatchdogModel()
    var body: some Scene {
        WindowGroup("Song Leveler Watchdog") { WatchdogView().environmentObject(m).frame(minWidth: 520, minHeight: 520)
            .onAppear { if CommandLine.arguments.contains("--autostart") { m.autostartIfWasOn() } } }
        MenuBarExtra { Text(m.status); Toggle("Failover ON", isOn: Binding(get: { m.armed }, set: { m.setArmed($0) })); Button("Return to leveler") { m.returnToLeveler() }.disabled(!m.failedOver) }
            label: { Image(systemName: m.failedOver ? "exclamationmark.shield.fill" : (m.armed ? "shield.lefthalf.filled" : "shield.slash")).foregroundStyle(m.failedOver ? .red : (m.armed ? .green : .gray)) }
    }
}

struct Light: View {
    let on: Bool, label: String, detail: String
    var body: some View { HStack { Circle().fill(on ? .green : .orange).frame(width: 18, height: 18); Text(label).bold(); Text(detail).foregroundStyle(.secondary) } }
}

struct WatchdogView: View {
    @EnvironmentObject var m: WatchdogModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Toggle(isOn: Binding(get: { m.armed }, set: { m.setArmed($0) })) { Text(m.armed ? "Failover ON" : "Failover OFF").font(.title.bold()) }
                    .toggleStyle(.switch).tint(.green)
            }
            Text(m.status).font(.title3.bold()).foregroundStyle(m.failedOver ? .red : .primary)
            if !m.armed { Text("OFF means fully inert: no audio stream is open, nothing is sent to the M32, and no process is ever stopped.").font(.callout).foregroundStyle(.secondary) }
            Light(on: m.heartbeatOK, label: "App heartbeat", detail: m.heartbeatDetail)
            Light(on: m.streamReady, label: "Passthrough stream", detail: m.streamReady ? "ready" : "not running")
            Light(on: m.m32Linked, label: "M32 link", detail: m.m32Linked ? "replying" : "no reply")
            HStack {
                Button("Return to leveler") { m.returnToLeveler() }.disabled(!m.failedOver)
                Button("Simulate crash") { m.simulateCrash() }
            }
            GroupBox("Setup") {
                Form {
                    TextField("M32 IP", text: m.binding(\.m32IP))
                    TextField("Main channels", text: m.binding(\.mainChannels))
                    TextField("Backup channels", text: m.binding(\.backupChannels))
                    TextField("Input device", text: m.binding(\.inputName))
                    TextField("Output device", text: m.binding(\.outputName))
                    TextField("Output offset (0 = ch 1/2)", value: m.binding(\.outputOffset), format: .number)
                }
            }
            Text("Log").bold()
            List(m.log.reversed(), id: \.self) { Text($0).font(.caption.monospaced()) }
        }.padding(16)
    }
}

extension WatchdogModel {
    func binding<T>(_ kp: ReferenceWritableKeyPath<WatchdogModel, T>) -> Binding<T> { Binding(get: { self[keyPath: kp] }, set: { self[keyPath: kp] = $0 }) }
}
