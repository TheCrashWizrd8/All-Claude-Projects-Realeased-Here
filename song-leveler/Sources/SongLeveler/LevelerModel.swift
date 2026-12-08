import SwiftUI
import AudioIO
import LevelerCore
import LibraryKit
import ProPresenterKit
import ServiceManagement

@MainActor
final class LevelerModel: ObservableObject {
    let engine = AudioEngine(heartbeatName: "/songleveler.heartbeat")
    let processor = LevelerProcessor(sampleRate: 48_000)
    @Published var devices: [AudioDeviceInfo] = []
    @Published var inputID: AudioDeviceInfo.ID?
    @Published var outputID: AudioDeviceInfo.ID?
    @Published var outputChannelOffset = 0           // 0 = ch 1/2
    @Published var bufferFrames: UInt32 = 128
    @Published var running = false
    @Published var message: String?
    @Published var meters = LevelerMeters()
    @Published var settings = LevelerSettings() { didSet { processor.settings = settings; save() } }
    @Published var presets: [Preset] = PresetStore.load()
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    private var timer: Timer?
    private var wantRunning = false                  // the operator's intent; the supervisor restarts toward this
    private var lastRender = 0, lastRenderCheck = Date(), lastRetry = Date.distantPast
    private var lastSongCount = 0, lastUnderruns = 0
    private let hotkey = GlobalHotkey()
    private let log = EventLog.shared

    init() {
        refreshDevices()
        let p = processor
        engine.render = { l, r, n in p.process(left: l, right: r, frames: n) }
        engine.onError = { [weak self] m in Task { @MainActor in self?.message = m } }
        restore()
        if ppLinkOn { setPPLink(true) }                                   // reconnect to ProPresenter if it was on
        if CommandLine.arguments.contains("--autostart") { start() }      // watchdog relaunch / launch at login
        hotkey.register { [weak self] in Task { @MainActor in self?.toggleBypass() } }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.supervise() } }
        log.log("launched" + (CommandLine.arguments.contains("--autostart") ? " (autostart)" : ""))
    }

    private func tick() {
        meters = processor.meters
        if meters.songCount != lastSongCount {
            lastSongCount = meters.songCount
            log.log("new song detected (#\(lastSongCount)), gain \(String(format: "%+.1f", meters.gainDB)) dB")
        }
        if engine.underruns != lastUnderruns { log.log("dropout: \(engine.underruns - lastUnderruns) buffer underrun(s)"); lastUnderruns = engine.underruns }
    }

    /// Once a second: if the stream should be running but is dead (device unplugged, sample-rate change,
    /// interface power-cycled) show red, then retry every 2 s until audio resumes by itself.
    private func supervise() {
        guard wantRunning else { return }
        let now = Date()
        if running {
            if engine.renderCount != lastRender { lastRender = engine.renderCount; lastRenderCheck = now; return }
            guard now.timeIntervalSince(lastRenderCheck) > 1.0 else { return }
            running = false; message = "Audio device lost. Retrying…"; engine.stop()
            log.log("device lost: render stalled; retrying every 2 s")
        }
        guard now.timeIntervalSince(lastRetry) >= 2 else { return }
        lastRetry = now
        devices = AudioDevices.all()
        if let u = d.string(forKey: "inputUID"), let x = devices.first(where: { $0.uid == u }) { inputID = x.id }     // IDs change after a replug
        if let u = d.string(forKey: "outputUID"), let x = devices.first(where: { $0.uid == u }) { outputID = x.id }
        guard devices.contains(where: { $0.id == inputID }), devices.contains(where: { $0.id == outputID }) else { return }
        begin(logResume: true)
    }

    func refreshDevices() {
        devices = AudioDevices.all()
        if inputID == nil { inputID = devices.first { $0.name.contains("BlackHole") && $0.inputChannels >= 2 }?.id }
        if outputID == nil { outputID = devices.first { $0.outputChannels >= 2 && !$0.name.contains("BlackHole") }?.id }
    }

    // Saved between launches so a restart (crash recovery, return from failover) comes back as it was.
    private let d = UserDefaults.standard
    private func save() {
        d.set(inputs.first { $0.id == inputID }?.uid, forKey: "inputUID"); d.set(outputs.first { $0.id == outputID }?.uid, forKey: "outputUID")
        d.set(outputChannelOffset, forKey: "offset"); d.set(Int(bufferFrames), forKey: "buffer")
        d.set(settings.bypass, forKey: "bypass"); d.set(settings.targetLUFS, forKey: "target")
        d.set(settings.speed.rawValue, forKey: "speed"); d.set(settings.maxBoostDB, forKey: "boost"); d.set(settings.maxCutDB, forKey: "cut")
    }
    private func restore() {
        if let u = d.string(forKey: "inputUID"), let x = devices.first(where: { $0.uid == u }) { inputID = x.id }
        if let u = d.string(forKey: "outputUID"), let x = devices.first(where: { $0.uid == u }) { outputID = x.id }
        outputChannelOffset = d.integer(forKey: "offset")
        if d.integer(forKey: "buffer") > 0 { bufferFrames = UInt32(d.integer(forKey: "buffer")) }
        var s = settings
        if d.object(forKey: "bypass") != nil { s.bypass = d.bool(forKey: "bypass") }      // first launch stays in bypass
        if d.object(forKey: "target") != nil { s.targetLUFS = d.double(forKey: "target"); s.maxBoostDB = d.double(forKey: "boost"); s.maxCutDB = d.double(forKey: "cut") }
        if let sp = d.string(forKey: "speed"), let v = SpeedPreset(rawValue: sp) { s.speed = v }
        settings = s
    }

    var inputs: [AudioDeviceInfo] { devices.filter { $0.inputChannels >= 2 } }
    var outputs: [AudioDeviceInfo] { devices.filter { $0.outputChannels >= 2 } }

    func start() { wantRunning = true; begin(logResume: false) }

    private func begin(logResume: Bool) {
        guard let i = devices.first(where: { $0.id == inputID }), let o = devices.first(where: { $0.id == outputID }) else {
            message = "Choose an input and an output device in Settings."; return
        }
        do {
            try engine.start(input: i, output: o, outputChannelOffset: outputChannelOffset, bufferFrames: bufferFrames)
            running = true; lastRender = engine.renderCount; lastRenderCheck = Date()
            if i.sampleRate != 48_000 || o.sampleRate != 48_000 {
                message = "Sample rate is not 48 kHz (in \(Int(i.sampleRate)), out \(Int(o.sampleRate))). Fix it in Audio MIDI Setup."
            } else { message = nil }
            save()
            log.log((logResume ? "audio resumed: " : "started: ") + "\(i.name) -> \(o.name), buffer \(bufferFrames), ch offset \(outputChannelOffset)")
        } catch { running = false; message = error.localizedDescription; log.log("start failed: \(error.localizedDescription)") }
    }

    /// Clean stop before an in-place update: marks the stream as stopped on purpose so the watchdog does not fail over.
    func stopForUpdate() { wantRunning = false; engine.stop(); running = false; log.log("stopping for update") }

    func stop() { wantRunning = false; engine.stop(); running = false; log.log("stopped by operator") }

    // MARK: ProPresenter library (phase 2): pre-measured loudness per file

    let library = LoudnessLibrary()
    @Published var libraryFolders: [String] = UserDefaults.standard.stringArray(forKey: "libraryFolders") ?? []
    @Published var scanText = ""
    @Published var scanning = false
    @Published var nowPlaying: String?
    private var cancelScan = false

    func addLibraryFolder(_ url: URL) {
        guard !libraryFolders.contains(url.path) else { return }
        libraryFolders.append(url.path); UserDefaults.standard.set(libraryFolders, forKey: "libraryFolders")
    }
    func removeLibraryFolder(_ path: String) {
        libraryFolders.removeAll { $0 == path }; UserDefaults.standard.set(libraryFolders, forKey: "libraryFolders")
    }

    func scanLibrary() {
        guard !scanning else { return }
        scanning = true; cancelScan = false; scanText = "Scanning…"
        let folders = libraryFolders.map { URL(fileURLWithPath: $0) }, lib = library
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let r = lib.scan(folders: folders, cancelled: { self?.cancelScan ?? true }, progress: { p in
                Task { @MainActor in self?.scanText = "\(p.done) of \(p.total): \(p.current)" }
            })
            Task { @MainActor in
                self?.scanning = false
                self?.scanText = "Done: \(r.measured) measured, \(r.cached) already known, \(r.failed) unreadable. \(lib.count) files in the library."
                self?.log.log("library scan: \(r.measured) measured, \(r.cached) cached, \(r.failed) failed")
            }
        }
    }
    func cancelLibraryScan() { cancelScan = true }

    // MARK: ProPresenter link (read-only): which song just started, so its pre-measured gain can be applied at once

    @Published var ppHost = UserDefaults.standard.string(forKey: "ppHost") ?? "127.0.0.1" { didSet { UserDefaults.standard.set(ppHost, forKey: "ppHost") } }
    @Published var ppPort = UserDefaults.standard.integer(forKey: "ppPort") { didSet { UserDefaults.standard.set(ppPort, forKey: "ppPort") } }
    @Published var ppLinkOn = UserDefaults.standard.bool(forKey: "ppLinkOn")
    @Published var ppStatus = "Off"
    @Published var ppVersion: String?
    private var ppLink: ProPresenterLink?
    private var rawLogged = 0

    func setPPLink(_ on: Bool) {
        ppLinkOn = on; UserDefaults.standard.set(on, forKey: "ppLinkOn")
        ppLink?.stop(); ppLink = nil
        guard on else { ppStatus = "Off"; return }
        guard ppPort > 0 else { ppStatus = "Enter ProPresenter's API port (Settings → Network in ProPresenter)"; ppLinkOn = false; return }
        let link = ProPresenterLink(host: ppHost, port: ppPort)
        link.onState = { [weak self] st in Task { @MainActor in self?.ppState(st) } }
        link.onCue = { [weak self] cue in Task { @MainActor in self?.handleCue(cue) } }
        link.onRaw = { [weak self] raw in Task { @MainActor in
            guard let self, self.rawLogged < 40 else { return }
            self.rawLogged += 1; self.log.log("propresenter raw: \(raw)")          // first few messages, to see what this version sends
        } }
        ppLink = link; link.start()
    }

    private func ppState(_ s: ProPresenterLink.State) {
        switch s {
        case .stopped: ppStatus = "Off"
        case .connecting: ppStatus = "Connecting…"
        case .connected: ppStatus = "Connected"; log.log("propresenter: connected")
        case .failed(let m): ppStatus = "Not connected (\(m)). Audio is unaffected; the live leveler is doing the work."
        }
    }

    func testPPConnection() {
        ppVersion = nil; ppStatus = "Testing…"
        let h = ppHost, p = ppPort
        Task {
            let v = await ProPresenterLink.fetchVersion(host: h, port: p)
            ppVersion = v
            ppStatus = v.map { "Reached \($0)" } ?? "No answer. Check that ProPresenter's network API is on and the port is right."
        }
    }

    /// A cue started in ProPresenter. Known file: jump to its pre-measured gain. Unknown or ambiguous: do nothing, the live leveler handles it.
    func handleCue(_ cue: CueEvent) {
        guard running, !settings.bypass else { nowPlaying = "\(cue.name) (leveler is bypassed or stopped)"; return }
        switch CueResolver.resolve(cue, in: library) {
        case .measured(let e):
            let g = min(settings.maxBoostDB, max(-settings.maxCutDB, settings.targetLUFS - e.lufs))
            processor.jumpGain(toDB: g)
            nowPlaying = "\(cue.name): \(String(format: "%+.1f", g)) dB applied (measured \(String(format: "%.1f", e.lufs)) LUFS)"
            log.log("cue \(cue.layer.rawValue) '\(cue.name)': pre-measured \(String(format: "%.1f", e.lufs)) LUFS, gain \(String(format: "%+.1f", g)) dB")
        case .ambiguous(let n):
            nowPlaying = "\(cue.name): \(n) different files share this name, using the live leveler"
            log.log("cue '\(cue.name)': ambiguous (\(n) files), live leveler only")
        case .unknown:
            nowPlaying = "\(cue.name): not in the library, using the live leveler"
            log.log("cue '\(cue.name)': not in library, live leveler only")
        }
    }

    /// Starts the separate failover watchdog (detached, so quitting this app doesn't stop it).
    func startWatchdog() {
        let exe = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/SongLevelerWatchdog").path
        guard FileManager.default.isExecutableFile(atPath: exe) else { message = "Watchdog not found in this build."; return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "nohup \"$0\" >/dev/null 2>&1 &", exe]
        try? p.run(); log.log("watchdog started")
    }

    func toggleBypass() { settings.bypass.toggle(); log.log(settings.bypass ? "bypass ON" : "bypass OFF") }

    // MARK: presets, login item, quit

    func savePreset(named name: String) {
        let n = name.trimmingCharacters(in: .whitespaces); guard !n.isEmpty else { return }
        presets.removeAll { $0.name == n }; presets.append(Preset(name: n, settings: settings)); PresetStore.save(presets)
        log.log("preset saved: \(n)")
    }
    /// Recalling a preset never flips bypass, so it can't surprise the operator mid-song.
    func recall(_ p: Preset) { var s = p.settings; s.bypass = settings.bypass; settings = s; log.log("preset recalled: \(p.name)") }
    func deletePreset(_ p: Preset) { presets.removeAll { $0 == p }; PresetStore.save(presets) }

    func setLaunchAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; launchAtLogin = on }
        catch { message = "Launch at login needs the signed app bundle: \(error.localizedDescription)"; launchAtLogin = false }
    }

    /// Quitting stops the audio, so ask first.
    func confirmQuit() {
        let a = NSAlert(); a.messageText = "Quit Song Leveler?"
        a.informativeText = "Audio to the M32 stops (the watchdog will take over playback)."
        a.addButton(withTitle: "Cancel"); a.addButton(withTitle: "Quit")
        if a.runModal() == .alertSecondButtonReturn { engine.stop(); NSApp.terminate(nil) }
    }

    var statusColor: Color {
        if !running { return .red }
        return settings.bypass || meters.silent ? .orange : .green
    }
    var statusText: String {
        if !running { return message ?? "Stopped" }
        return settings.bypass ? "Bypassed" : (meters.silent ? "Input silent" : "Processing")
    }
}
