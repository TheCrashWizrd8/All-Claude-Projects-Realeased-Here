import SwiftUI
import AudioIO
import LevelerCore

// MARK: main window: Input  ->  Leveling  ->  Output, with the backup route underneath

struct MainView: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let msg = m.message {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 8) {
                InputCard()
                Arrow()
                LevelingCard()
                Arrow()
                OutputCard()
            }
            BackupCard()
            Spacer(minLength: 0)
        }.padding(20)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Circle().fill(m.statusColor).frame(width: 40, height: 40).accessibilityLabel("Status: \(m.statusText)")
            VStack(alignment: .leading, spacing: 2) {
                Text(m.statusText).font(.title.bold())
                Text(m.nowPlaying.map { "♪ \($0)" } ?? (m.running ? "Waiting for the next song" : "Press Start when ProPresenter is ready"))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button { openAppSettings() } label: { Label("Settings", systemImage: "gearshape") }.controlSize(.large)
            Button(m.running ? "Stop" : "Start") { m.running ? m.stop() : m.start() }.controlSize(.large)
            Button(m.settings.bypass ? "Turn leveling on" : "Bypass") { m.toggleBypass() }
                .keyboardShortcut("b", modifiers: [])
                .controlSize(.large).buttonStyle(.borderedProminent).tint(m.settings.bypass ? .green : .orange)
        }
    }
}

func openAppSettings() {
    NSApp.activate(ignoringOtherApps: true)
    if #available(macOS 14, *) { NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) }
    else { NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil) }
}

private struct Arrow: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.title2.weight(.semibold)).foregroundStyle(.tertiary).frame(width: 18).padding(.top, 120)
    }
}

/// One step of the signal path.
private struct Card<Content: View>: View {
    let step: String, title: String, subtitle: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(step).font(.caption.bold()).foregroundStyle(.white).frame(width: 20, height: 20).background(Circle().fill(Color.accentColor))
                Text(title).font(.headline)
            }
            Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            content
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 270, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.06)))
    }
}

private struct InputCard: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        Card(step: "1", title: "Input", subtitle: "Where ProPresenter's audio comes in.") {
            Picker("Source", selection: $m.inputID) {
                if m.inputs.isEmpty { Text("None found").tag(AudioDeviceInfo.ID?.none) }
                ForEach(m.inputs) { Text($0.name).tag(Optional($0.id)) }
            }.labelsHidden()
            Text(m.isTapInput ? "No driver needed: the app copies ProPresenter's audio. ProPresenter keeps playing to its own output."
                              : "Set ProPresenter's audio output to this device.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            LevelMeter(title: "Input level", peak: Double(m.meters.inputPeak))
            StatusLine(text: m.inputStatus, good: m.running && m.meters.inputPeak > 0.0003)
        }
    }
}

private struct LevelingCard: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        Card(step: "2", title: "Leveling", subtitle: m.settings.bypass ? "Bypassed: audio passes straight through, untouched." : "Turns every song up or down to the same loudness.") {
            VStack(alignment: .leading, spacing: 0) {
                Text(m.settings.bypass ? "—" : gainText).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                Text(m.settings.bypass ? "no change" : gainCaption).font(.caption).foregroundStyle(.secondary)
            }
            LabeledSlider(title: "Target", value: $m.settings.targetLUFS, range: -30...(-10), step: 0.5,
                          text: String(format: "%.1f LUFS", m.settings.targetLUFS), labelWidth: 52, valueWidth: 74)
            Picker("Speed", selection: $m.settings.speed) { ForEach(SpeedPreset.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).labelsHidden()
            DisclosureGroup("Limits") {
                VStack(spacing: 6) {
                    LabeledSlider(title: "Max boost", value: $m.settings.maxBoostDB, range: 0...18, step: 1, text: "+\(Int(m.settings.maxBoostDB)) dB", labelWidth: 70, valueWidth: 52)
                    LabeledSlider(title: "Max cut", value: $m.settings.maxCutDB, range: 0...24, step: 1, text: "−\(Int(m.settings.maxCutDB)) dB", labelWidth: 70, valueWidth: 52)
                }.padding(.top, 4)
            }.font(.callout)
            Spacer(minLength: 0)
            StatusLine(text: m.meters.limiterReductionDB < 0.05 ? "Peak limiter: idle" : String(format: "Peak limiter: reducing %.1f dB", m.meters.limiterReductionDB), good: false)
        }
    }
    private var gainText: String { String(format: "%+.1f dB", m.meters.gainDB) }
    private var gainCaption: String { m.meters.gainDB > 0.05 ? "volume boost" : m.meters.gainDB < -0.05 ? "volume reduction" : "no change needed" }
}

private struct OutputCard: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        Card(step: "3", title: "Output", subtitle: "Where the leveled audio goes.") {
            Picker("Interface", selection: $m.outputID) {
                if m.outputs.isEmpty { Text("None found").tag(AudioDeviceInfo.ID?.none) }
                ForEach(m.outputs) { Text($0.name).tag(Optional($0.id)) }
            }.labelsHidden()
            HStack {
                Text("Outputs").font(.callout)
                Picker("Outputs", selection: $m.outputChannelOffset) {
                    ForEach(0..<m.outputPairCount, id: \.self) { Text($0 * 2 + 1 == 1 ? "1–2" : "\($0 * 2 + 1)–\($0 * 2 + 2)").tag($0 * 2) }
                }.labelsHidden().frame(width: 90)
                Spacer()
            }
            Text("Plays on interface outputs \(m.leveledPairText), which feed M32 channels \(m.m32Main).")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            LevelMeter(title: "Output level", peak: Double(m.meters.outputPeak))
            StatusLine(text: m.outputStatus, good: m.running)
        }
    }
}

private struct BackupCard: View {
    @EnvironmentObject var m: LevelerModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled").foregroundStyle(.secondary)
                Text("Backup route").font(.headline)
                Text("used only if this app stops").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Start watchdog") { m.startWatchdog() }
                Button("Mixer settings…") { openAppSettings() }
            }
            HStack(spacing: 8) {
                Chip("ProPresenter")
                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                Chip("Interface outputs \(m.backupPairText)")
                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                Chip("M32 channels \(m.m32Backup)")
                Spacer()
            }
            Text(m.m32Problem.map { "Failover is not set up yet: \($0)" }
                 ?? "Set ProPresenter's own audio output to the interface's outputs \(m.backupPairText). It plays there untouched, and the M32 channels stay muted until the watchdog finds this app has stopped.")
                .font(.caption).foregroundStyle(m.m32Problem == nil ? Color.secondary : Color.orange).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.06)))
    }
}

private struct Chip: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View {
        Text(text).font(.callout).padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(Color.primary.opacity(0.1)))
    }
}

private struct StatusLine: View {
    let text: String, good: Bool
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(good ? Color.green : Color.secondary.opacity(0.5)).frame(width: 8, height: 8).padding(.top, 5)
            Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A single level bar: green, then amber near the top, red at the clip point.
struct LevelMeter: View {
    let title: String, peak: Double
    private let range = -60.0...0.0
    var body: some View {
        let db = peak.dB
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(title).font(.callout); Spacer(); Text(db <= -119 ? "—" : String(format: "%.0f dB", db)).font(.callout).monospacedDigit().foregroundStyle(.secondary) }
            GeometryReader { g in
                let frac = CGFloat((min(max(db, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.12))
                    RoundedRectangle(cornerRadius: 4).fill(db > -1 ? Color.red : db > -6 ? Color.orange : Color.green).frame(width: g.size.width * frac)
                }
            }.frame(height: 16)
        }
        .accessibilityElement(children: .combine)
    }
}
