import Foundation
import CShim
import WatchdogKit

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") { print("\(ok ? "PASS" : "FAIL")  \(name)\(detail.isEmpty ? "" : ": " + detail)"); if !ok { failures += 1 } }

// OSC round trips
let m = OSCMessage("/ch/05/mix/on", [.int(1)])
check("OSC int message", OSC.decode(OSC.encode(m)) == m)
let m2 = OSCMessage("/meters", [.string("/meters/1"), .int(0), .int(0), .int(1), .float(0.5), .blob([1, 2, 3])])
check("OSC mixed args", OSC.decode(OSC.encode(m2)) == m2)
check("OSC padding", OSC.encode(m).count % 4 == 0 && OSC.encode(OSCMessage("/info")).count == 12)
let b = OSC.bundle([m, OSCMessage("/ch/03/mix/on", [.int(0)])])
check("OSC bundle header", Array(b.prefix(8)) == Array("#bundle\0".utf8) && b.count == 16 + 4 + OSC.encode(m).count + 4 + OSC.encode(OSCMessage("/ch/03/mix/on", [.int(0)])).count)
let blob: [UInt8] = [2, 0, 0, 0] + withUnsafeBytes(of: Float(1).bitPattern.littleEndian) { Array($0) } + withUnsafeBytes(of: Float(0.25).bitPattern.littleEndian) { Array($0) }
check("Meter blob", OSC.meterValues(fromBlob: blob) == [1, 0.25])

// Heartbeat: healthy run, then a stall
var hb = HeartbeatDetector()
var t = 0.0, c: UInt64 = 0, firstFail: Double?
for step in 0..<400 {                        // 3 ms callbacks
    t += 0.003
    if step < 200 { c += 1 }                 // app freezes after 0.6 s
    if hb.update(counter: c, error: 0, now: t) != .none, firstFail == nil { firstFail = t }
}
check("Heartbeat stall detected", firstFail != nil && firstFail! - 0.6 < 0.025 && firstFail! - 0.6 >= 0.020, "failed \(String(format: "%.1f", ((firstFail ?? 0) - 0.6) * 1000)) ms after last beat")
var hb2 = HeartbeatDetector()
check("Not armed before app starts", hb2.update(counter: 0, error: 0, now: 5) == .none)
check("App error is immediate", { var h = HeartbeatDetector(); _ = h.update(counter: 1, error: 0, now: 0); return h.update(counter: 2, error: 2, now: 0.003) == .appReportedError }())
check("Clean stop disarms", { var h = HeartbeatDetector(); _ = h.update(counter: 1, error: 0, now: 0); _ = h.update(counter: 1, error: 100, now: 0.001); return h.update(counter: 1, error: 100, now: 1) == .none }())

// Silent-feed detector
var sd = SilentFeedDetector(); var fail: Double?
for i in 0..<100 { let now = Double(i) * 0.05; if sd.update(mainLevel: 0, backupLevel: 0.1, now: now) != .none, fail == nil { fail = now } }
check("Silent feed after 150 ms", fail != nil && abs(fail! - 0.15) < 0.051, "at \(fail ?? -1) s")
var sd2 = SilentFeedDetector()
check("No trigger when both quiet", (0..<100).allSatisfy { sd2.update(mainLevel: 0, backupLevel: 0, now: Double($0) * 0.05) == .none })
check("No trigger when main has signal", (0..<100).allSatisfy { sd2.update(mainLevel: 0.1, backupLevel: 0.1, now: Double($0) * 0.05) == .none })

// M32 client against a fake desk on localhost
let fake = socket(AF_INET, SOCK_DGRAM, 0)
var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = 0; a.sin_addr.s_addr = inet_addr("127.0.0.1")
_ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fake, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
var alen = socklen_t(MemoryLayout<sockaddr_in>.size)
_ = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fake, $0, &alen) } }
let port = UInt16(bigEndian: a.sin_port)
var state: [Int: Int32] = [3: 1, 4: 1, 5: 0, 6: 0]
Thread.detachNewThread {
    var buf = [UInt8](repeating: 0, count: 2048)
    var from = sockaddr_storage(); var fl = socklen_t(MemoryLayout<sockaddr_storage>.size)
    func reply(_ m: OSCMessage, _ to: UnsafePointer<sockaddr>, _ l: socklen_t) { let d = OSC.encode(m); _ = sendto(fake, d, d.count, 0, to, l) }
    while true {
        let n = withUnsafeMutablePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fake, &buf, buf.count, 0, $0, &fl) } }
        if n <= 0 { continue }
        var msgs: [OSCMessage] = []
        if buf.starts(with: Array("#bundle".utf8)) {
            var i = 16
            while i + 4 <= n { let sz = Int(buf[i]) << 24 | Int(buf[i+1]) << 16 | Int(buf[i+2]) << 8 | Int(buf[i+3]); i += 4
                if let mm = OSC.decode(Array(buf[i..<(i + sz)])) { msgs.append(mm) }; i += sz }
        } else if let mm = OSC.decode(Array(buf[0..<n])) { msgs.append(mm) }
        for mm in msgs {
            if mm.address.hasSuffix("/mix/on"), let ch = Int(mm.address.dropFirst(4).prefix(2)) {
                if case .int(let v)? = mm.args.first { state[ch] = v }
                withUnsafePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { reply(OSCMessage(mm.address, [.int(state[ch] ?? 0)]), $0, fl) } }
            }
        }
    }
}
let client = M32Client(host: "127.0.0.1", port: port)
check("Client opens", client.open())
let t0 = Date()
let ok = client.switchPairs(unmute: [5, 6], mute: [3, 4])
check("Switch to backup confirmed", ok && state[5] == 1 && state[6] == 1 && state[3] == 0 && state[4] == 0, "\(Int(Date().timeIntervalSince(t0) * 1000)) ms")
check("Switch back confirmed", client.switchPairs(unmute: [3, 4], mute: [5, 6]) && state[3] == 1 && state[5] == 0)
let dead = M32Client(host: "127.0.0.1", port: 9)
_ = dead.open()
check("Unreachable desk fails cleanly", !dead.switchPairs(unmute: [5, 6], mute: [3, 4], attempts: 3) && !dead.linkUp)

// Layer 1 end to end: app beats in shared memory, then dies; the standby must open within the brief's 50 ms.
do {
    let name = "/songleveler.test.\(getpid())"
    let app = cs_heartbeat_open(name, 1)!, dog = cs_heartbeat_open(name, 0)!
    let sb = Standby(sampleRate: 48_000); sb.heartbeat = dog
    cs_flag_store(sb.armedFlag, 1)                     // master switch ON
    let n = 144                                        // 3 ms at 48 kHz
    var l = [Float](repeating: 0.5, count: n), r = l
    func cycle(_ beat: Bool) -> Float {
        if beat { cs_heartbeat_beat(app) }
        for i in 0..<n { l[i] = 0.5; r[i] = 0.5 }
        sb.process(&l, &r, n); usleep(3000); return l[n - 1]
    }
    var healthyQuiet = true
    for _ in 0..<100 { if cycle(true) != 0 { healthyQuiet = false } }
    check("Standby silent while app healthy", healthyQuiet && sb.mode == 0)
    // Wall-clock part: how long until the stall is detected and the app is "killed". Real time, so a loaded CI
    // VM can oversleep; allow a wider margin there. The 50 ms budget is checked strictly on a normal machine.
    let onCI = ProcessInfo.processInfo.environment["CI"] != nil
    let t0 = Date(); var detectedAt: Double?; var killedCycle: Int?; var unityCycles: Int?
    for cycle_ in 0..<80 {
        let out = cycle(false)
        if detectedAt == nil, cs_flag_load(sb.failFlag) != 0 {
            detectedAt = Date().timeIntervalSince(t0) * 1000
            cs_flag_store(sb.killedFlag, 1)                // stand-in for the watcher killing the app
            killedCycle = cycle_
        }
        if let k = killedCycle, unityCycles == nil, out > 0.49 { unityCycles = cycle_ - k }
    }
    let budget = onCI ? 150.0 : 50.0
    check("Stall detected and passthrough opened within \(Int(budget)) ms", detectedAt != nil && detectedAt! <= budget,
          "detected \(Int(detectedAt ?? -1)) ms after the last beat\(onCI ? " (CI margin: shared VM oversleeps)" : "")")
    // Deterministic part: counted in audio samples, so no scheduler jitter. 5 ms ramp = 240 samples = at most 2-3 callbacks of 144.
    check("Passthrough reaches unity within 3 callbacks (the 5 ms ramp, rounded up to whole 3 ms buffers)", unityCycles != nil && unityCycles! <= 3,
          "\(unityCycles ?? -1) callbacks of 144 samples (\(Double((unityCycles ?? 0) * 144) / 48.0) ms of audio)")
    check("Failure reason recorded", cs_flag_load(sb.failFlag) == FailureReason.heartbeatStopped.rawValue)
    cs_flag_store(sb.returnFlag, 1)
    var faded = false
    for _ in 0..<20 { if cycle(false) == 0 { faded = true; break } }
    check("Passthrough fades out on return", faded && sb.mode == 0 && cs_flag_load(sb.returnedFlag) == 1)
    shm_unlink(name)
}

// OFF switch: nothing may happen when disarmed.
do {
    let name = "/songleveler.test.off.\(getpid())"
    let app = cs_heartbeat_open(name, 1)!, dog = cs_heartbeat_open(name, 0)!
    let sb = Standby(sampleRate: 48_000); sb.heartbeat = dog            // armedFlag defaults to 0 = OFF
    let n = 144; var l = [Float](repeating: 0.5, count: n), r = l
    var leaked = false
    for i in 0..<120 {                                                   // app beats 40 cycles then dies; watchdog is OFF throughout
        if i < 40 { cs_heartbeat_beat(app) }
        for k in 0..<n { l[k] = 0.5; r[k] = 0.5 }
        sb.process(&l, &r, n); usleep(3000)
        if l[n - 1] != 0 { leaked = true }
    }
    check("OFF: stalled app does not trigger failover", sb.mode == 0 && cs_flag_load(sb.failFlag) == 0 && !leaked, "mode \(sb.mode), no flag, no audio emitted")
    cs_flag_store(sb.failFlag, 2)                                        // even a forced failure signal must be ignored
    for _ in 0..<10 { sb.process(&l, &r, n) }
    check("OFF: forced failure flag is ignored", sb.mode == 0 && l[0] == 0)
    shm_unlink(name)
}
do {
    state = [3: 1, 4: 1, 5: 0, 6: 0]
    client.writesEnabled = false
    let sent = client.switchPairs(unmute: [5, 6], mute: [3, 4], attempts: 5)
    check("OFF: no OSC write reaches the desk", !sent && state == [3: 1, 4: 1, 5: 0, 6: 0], "desk state unchanged")
    client.writesEnabled = true
}

// Shared config validation: a wrong value here would mute the wrong desk channels.
check("Config: normal values accepted", SharedConfig.validate(ip: "192.168.1.50", main: "3,4", backup: "5,6") == nil)
check("Config: friendly channel formats", SharedConfig.channelPair("3 and 4") == [3, 4] && SharedConfig.channelPair("5-6") == [5, 6] && SharedConfig.channelPair(" 7 , 8 ") == [7, 8])
check("Config: bad IP refused", SharedConfig.validate(ip: "192.168.1", main: "3,4", backup: "5,6") != nil && SharedConfig.validate(ip: "m32.local", main: "3,4", backup: "5,6") != nil && SharedConfig.validate(ip: "", main: "3,4", backup: "5,6") != nil)
check("Config: bad channels refused", ["0,4", "3", "3,3", "3,4,5", "33,34", "a,b", ""].allSatisfy { SharedConfig.validate(ip: "10.0.0.2", main: $0, backup: "5,6") != nil })
check("Config: overlapping pairs refused", SharedConfig.validate(ip: "10.0.0.2", main: "3,4", backup: "4,5") != nil)

print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
