import AudioIO
import CShim
import Darwin
import Foundation
import SwiftUI
import WatchdogKit

@MainActor
final class WatchdogModel: ObservableObject {
    @AppStorage("m32IP", store: SharedConfig.defaults) var m32IP = "192.168.1.50"
    @AppStorage("mainChannels", store: SharedConfig.defaults) var mainChannels = "3,4"
    @AppStorage("backupChannels", store: SharedConfig.defaults) var backupChannels = "5,6"
    @AppStorage("inputName", store: SharedConfig.defaults) var inputName = "BlackHole 2ch"
    @AppStorage("outputName", store: SharedConfig.defaults) var outputName = ""
    @AppStorage("outputOffset", store: SharedConfig.defaults) var outputOffset = 0
    @AppStorage("appPath", store: SharedConfig.defaults) var appPath = ""
    @AppStorage("armed", store: SharedConfig.defaults) var armedSetting = false      // remembered across launches; defaults to OFF
    @Published var armed = false

    @Published var heartbeatOK = false
    @Published var heartbeatDetail = "waiting for app"
    @Published var streamReady = false
    @Published var m32Linked = false
    @Published var failedOver = false
    @Published var status = "Not started"
    @Published var log: [String] = []

    let engine = AudioEngine()
    nonisolated let standby = Standby(sampleRate: 48_000)
    private var client: M32Client?
    private var silent = SilentFeedDetector()
    private var watching = false
    private var handled = false
    private let logQueue = DispatchQueue(label: "watchdog.log")
    private lazy var logURL: URL = {
        let d = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SongLeveler")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("watchdog.log")
    }()

    private var mainList: [Int] { SharedConfig.channelPair(mainChannels) ?? [] }
    private var backupList: [Int] { SharedConfig.channelPair(backupChannels) ?? [] }

    func autostartIfWasOn() { if armedSetting { setArmed(true) } }

    func note(_ s: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(s)"
        log.append(line); if log.count > 200 { log.removeFirst() }
        logQueue.async { [url = logURL] in
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write((line + "\n").data(using: .utf8)!); try? h.close() }
            else { try? (line + "\n").write(to: url, atomically: true, encoding: .utf8) }
        }
    }

    // MARK: start

    /// The master switch. ON opens the passthrough stream, the desk link and the watcher; OFF closes all three.
    func setArmed(_ on: Bool) {
        if on { arm() } else { disarm() }
    }

    private func disarm() {
        cs_flag_store(standby.armedFlag, 0)              // audio thread goes silent and inert first
        client?.writesEnabled = false                    // then no OSC write can leave this process
        for f in [standby.failFlag, standby.killedFlag, standby.returnFlag, standby.returnedFlag] { cs_flag_store(f, 0) }
        engine.stop(); streamReady = false
        client?.close(); client = nil; m32Linked = false
        watching = false; handled = false; armed = false; armedSetting = false
        silent = SilentFeedDetector()
        status = failedOver ? "OFF (desk left on backup pair; unmute channels yourself)" : "OFF: watchdog inactive, will not touch the desk"
        failedOver = false
        note("watchdog switched OFF")
    }

    private func arm() {
        guard !watching else { return }
        if let problem = SharedConfig.validate(ip: m32IP, main: mainChannels, backup: backupChannels) {
            status = "Can't turn on: \(problem)"; note("refused to arm: \(problem)"); armed = false; return
        }
        start()
        if watching { armed = true; armedSetting = true; client?.writesEnabled = true; cs_flag_store(standby.armedFlag, 1); note("watchdog switched ON") }
    }

    private func start() {
        guard !watching else { return }
        let devs = AudioDevices.all()
        guard let i = devs.first(where: { $0.name == inputName && $0.inputChannels >= 2 }),
              let o = devs.first(where: { $0.name == outputName && $0.outputChannels >= 2 }) else { status = "Choose devices"; note("devices not found: in '\(inputName)' out '\(outputName)'"); return }
        let sb = standby
        engine.render = { l, r, n in sb.process(l, r, n) }
        do { try engine.start(input: i, output: o, outputChannelOffset: outputOffset, bufferFrames: 128); streamReady = true }
        catch {
            status = error.localizedDescription; note("stream failed: \(error)")
            // direct capture can't start until ProPresenter has played audio: keep trying so the watchdog is never left off by accident
            if i.uid.hasPrefix(AudioDevices.tapUIDPrefix) { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.start() } }
            return
        }
        let c = M32Client(host: m32IP)
        c.writesEnabled = false           // enabled only once the master switch is ON
        if !c.open() { note("could not open UDP to \(m32IP)") }
        client = c
        watching = true; status = "ON: watching"; note("watching: in \(i.name), out \(o.name) +\(outputOffset), M32 \(m32IP)")
        Thread.detachNewThread { [weak self] in self?.watcherLoop() }
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in Task { @MainActor in self?.refreshLights() } }
    }

    private func refreshLights() {
        if standby.heartbeat == nil, let h = cs_heartbeat_open("/songleveler.heartbeat", 0) { standby.heartbeat = h; note("attached to app heartbeat") }
        if let h = standby.heartbeat {
            let e = cs_heartbeat_error(h)
            heartbeatOK = e == 0 && standby.mode == 0 || failedOver
            heartbeatDetail = e == 100 ? "app stopped on purpose" : (e != 0 ? "app error \(e)" : "beating")
            if failedOver { heartbeatOK = false }
        }
        m32Linked = client?.linkUp ?? false
    }

    // MARK: watcher thread: kills the app, switches the desk, watches the meters

    private nonisolated func watcherLoop() {
        var tick = 0
        while true {
            usleep(500)
            tick += 1
            if cs_flag_load(standby.armedFlag) == 0 { usleep(50_000); continue }      // OFF: never act
            let reason = Int(cs_flag_load(standby.failFlag))
            if reason != 0 { Task { @MainActor in self.handleFailure(reason) }; usleep(50_000) }
            if tick % 40 == 0 {                                      // every ~20 ms: meter-based detection
                Task { @MainActor in self.checkFeed() }
            }
        }
    }

    private func checkFeed() {
        // only while armed AND the app is demonstrably running (not stopped on purpose, counter moving)
        guard armed, let c = client, !failedOver, standby.mode == 0, let h = standby.heartbeat, standby.appIsLive, cs_heartbeat_error(h) == 0 else { silent = SilentFeedDetector(); return }
        let m = mainList.compactMap { c.inputLevel(channel: $0) }.max(), b = backupList.compactMap { c.inputLevel(channel: $0) }.max()
        guard let m, let b else { return }
        if silent.update(mainLevel: m, backupLevel: b, now: Date().timeIntervalSinceReferenceDate) != .none, cs_flag_load(standby.failFlag) == 0 {
            cs_flag_store(standby.failFlag, Int32(FailureReason.silentFeed.rawValue))
        }
    }

    private func handleFailure(_ code: Int) {
        guard armed, !handled, cs_flag_load(standby.armedFlag) == 1 else { cs_flag_store(standby.failFlag, 0); return }
        handled = true
        let reason = FailureReason(rawValue: code) ?? .none
        let t0 = Date()
        // stop the app first so it can't play over the passthrough
        killApp()
        cs_flag_store(standby.killedFlag, 1)
        failedOver = true; status = "FAILED OVER: \(reason)"
        note("FAILURE (\(reason)): app stopped, passthrough opening")
        NSSound.beep()
        guard let c = client else { return }
        let on = backupList, off = mainList
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = c.switchPairs(unmute: on, mute: off)
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            Task { @MainActor in
                self.note(ok ? "M32 switched to backup pair, confirmed after \(ms) ms" : "M32 switch unavailable (no confirmation)")
                if !ok { self.status = "FAILED OVER (M32 switch unavailable)" }
            }
        }
    }

    /// SIGKILL the app, but only if the stored pid still belongs to a SongLeveler process (the pid can be stale after a clean stop).
    private func killApp() {
        guard let h = standby.heartbeat, h.pointee.appPid > 1 else { return }
        let pid = pid_t(h.pointee.appPid)
        var name = [CChar](repeating: 0, count: 256)
        guard proc_name(pid, &name, 255) > 0, String(cString: name).hasPrefix("SongLeveler"), String(cString: name) != "SongLevelerWatchdog" else {
            note("not killing pid \(pid): not a SongLeveler process"); return
        }
        kill(pid, SIGKILL)
    }

    // MARK: return to leveler

    func returnToLeveler() {
        guard armed, failedOver else { return }
        status = "Relaunching app…"
        let path = appPath.isEmpty ? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("SongLeveler").path : appPath
        let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = ["--autostart"]
        do { try p.run(); note("relaunched app: \(path)") } catch { status = "Could not launch app"; note("launch failed: \(error)"); return }
        guard let c = client else { return }
        let on = mainList, off = backupList, sb = standby
        DispatchQueue.global().async {
            // wait for the app to be healthy for 5 s straight
            var healthySince: Date?; var lastCount: UInt64 = 0; let deadline = Date().addingTimeInterval(40)
            while Date() < deadline {
                usleep(50_000)
                guard let h = sb.heartbeat else { continue }
                let n = cs_heartbeat_read(h), e = cs_heartbeat_error(h)
                if n != lastCount && e == 0 { healthySince = healthySince ?? Date() } else if n == lastCount || e != 0 { healthySince = nil }
                lastCount = n
                if let s = healthySince, Date().timeIntervalSince(s) >= 5 { break }
            }
            guard healthySince != nil else { Task { @MainActor in self.status = "App did not become healthy; staying on passthrough"; self.note("return aborted: app unhealthy") }; return }
            cs_flag_store(sb.returnFlag, 1)
            while cs_flag_load(sb.returnedFlag) == 0 { usleep(1000) }
            let ok = c.switchPairs(unmute: on, mute: off)
            Task { @MainActor in
                cs_flag_store(sb.failFlag, 0); cs_flag_store(sb.killedFlag, 0); cs_flag_store(sb.returnFlag, 0); cs_flag_store(sb.returnedFlag, 0)
                self.handled = false; self.failedOver = false; self.silent = SilentFeedDetector()
                self.status = ok ? "Watching" : "Back on leveler (M32 switch unconfirmed)"
                self.note(ok ? "returned to leveler, M32 back on main pair" : "returned to leveler but M32 switch unconfirmed")
            }
        }
    }

    /// For rehearsal: kill the app as a crash would.
    func simulateCrash() {
        guard armed else { note("simulate crash ignored: watchdog is OFF"); return }
        note("simulating crash: SIGKILL app"); killApp()
    }
}
