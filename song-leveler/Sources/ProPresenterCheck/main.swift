import Foundation
import LibraryKit
import ProPresenterKit

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") { print("\(ok ? "PASS" : "FAIL")  \(name)\(detail.isEmpty ? "" : ": " + detail)"); if !ok { failures += 1 } }
func update(_ url: String, _ data: [String: Any]) -> String {
    String(decoding: try! JSONSerialization.data(withJSONObject: ["url": url, "data": data]), as: UTF8.self)
}
func su(_ url: String, _ data: [String: Any]) -> StatusUpdate { StatusUpdate(url: url, data: data, raw: "") }

// ---- Stream parser
var parser = StatusStreamParser()
let m1 = update("transport/audio/current", ["is_playing": true, "name": "Oceans", "duration": 301.5])
let m2 = update("transport/audio/current", ["is_playing": false, "name": "Oceans", "duration": 301.5])
let wire = Data((m1 + "\r\n\r\n" + m2 + "\r\n\r\n").utf8)
check("Parser: two messages in one chunk", parser.feed(wire).count == 2)
var p2 = StatusStreamParser(); var got: [StatusUpdate] = []
for i in stride(from: 0, to: wire.count, by: 7) { got += p2.feed(wire.subdata(in: i..<min(wire.count, i + 7))) }
check("Parser: messages split across network chunks", got.count == 2 && got[0].url == "transport/audio/current", "\(got.count) messages from 7-byte pieces")
var p3 = StatusStreamParser()
check("Parser: garbage is ignored, not fatal", p3.feed(Data("not json\r\n\r\n".utf8)).isEmpty && p3.feed(wire).count == 2)
var p4 = StatusStreamParser()
check("Parser: one JSON per line", p4.feed(Data((m1 + "\n" + m2 + "\r\n\r\n").utf8)).count == 2)

// ---- Cue tracker
var tr = CueTracker()
check("Tracker: not playing gives no cue", tr.handle(su("transport/audio/current", ["is_playing": false, "name": "A"])) == nil)
let c1 = tr.handle(su("transport/audio/current", ["is_playing": true, "name": "Oceans", "duration": 301.5]))
check("Tracker: start gives a cue", c1?.name == "Oceans" && c1?.layer == .audio && c1?.duration == 301.5)
check("Tracker: repeated update for the same song gives nothing", tr.handle(su("transport/audio/current", ["is_playing": true, "name": "Oceans"])) == nil)
check("Tracker: next song gives a cue", tr.handle(su("transport/audio/current", ["is_playing": true, "name": "Reckless Love"]))?.name == "Reckless Love")
_ = tr.handle(su("transport/audio/current", ["is_playing": false, "name": "Reckless Love"]))
check("Tracker: same song replayed after a stop gives a cue", tr.handle(su("transport/audio/current", ["is_playing": true, "name": "Reckless Love"])) != nil)
check("Tracker: layers are independent", tr.handle(su("transport/presentation/current", ["is_playing": true, "name": "Reckless Love"]))?.layer == .presentation)
check("Tracker: other endpoints ignored", tr.handle(su("timers/current", ["is_playing": true, "name": "x"])) == nil)
var trp = CueTracker()
check("Tracker: file path picked up when present",
      trp.handle(su("transport/audio/current", ["is_playing": true, "name": "x", "media": ["file": "file:///Users/me/Music/x.wav"]]))?.filePath == "/Users/me/Music/x.wav")
check("Tracker: leading /v1/ accepted", CueTracker.layer(forURL: "/v1/transport/audio/current") == .audio)

// ---- Resolver against a real (tiny) library
func writeWAV(_ url: URL, dB: Double) {
    let n = 48_000 * 5; var d = Data()
    func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
    func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
    d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + n * 4)); d.append("WAVEfmt ".data(using: .ascii)!)
    u32(16); u16(1); u16(2); u32(48_000); u32(192_000); u16(4); u16(16); d.append("data".data(using: .ascii)!); u32(UInt32(n * 4))
    let a = pow(10, dB / 20)
    var pcm = [Int16](repeating: 0, count: n * 2)
    for i in 0..<n { let v = Int16(a * sin(2 * .pi * 1000 * Double(i) / 48_000) * 32767); pcm[2*i] = v; pcm[2*i+1] = v }
    pcm.withUnsafeBytes { d.append(contentsOf: $0) }; try! d.write(to: url)
}
let root = FileManager.default.temporaryDirectory.appendingPathComponent("pp-check-\(getpid())")
let a = root.appendingPathComponent("A"), b = root.appendingPathComponent("B")
try! FileManager.default.createDirectory(at: a, withIntermediateDirectories: true); try! FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }
writeWAV(a.appendingPathComponent("Oceans.wav"), dB: -14)
writeWAV(a.appendingPathComponent("Reckless Love.wav"), dB: -10)
writeWAV(a.appendingPathComponent("Twin.wav"), dB: -12); writeWAV(b.appendingPathComponent("Twin.wav"), dB: -20)   // same name, different loudness
let lib = LoudnessLibrary(cacheURL: root.appendingPathComponent("c.json")); lib.scan(folders: [root])
func res(_ name: String, path: String? = nil) -> CueResolution { CueResolver.resolve(CueEvent(layer: .audio, name: name, filePath: path, duration: nil), in: lib) }
if case .measured(let e) = res("Oceans") { check("Resolver: unique name, no extension", abs(e.lufs - (-14)) < 0.2, String(format: "%.1f LUFS", e.lufs)) } else { check("Resolver: unique name", false) }
if case .measured = res("reckless love.WAV") { check("Resolver: case-insensitive, with extension", true) } else { check("Resolver: case-insensitive, with extension", false) }
if case .measured(let e) = res("anything", path: a.appendingPathComponent("Oceans.wav").path) { check("Resolver: exact path wins over name", e.path.hasSuffix("A/Oceans.wav")) } else { check("Resolver: exact path", false) }
check("Resolver: same name, different loudness is ambiguous (never guessed)", res("Twin") == .ambiguous(2))
check("Resolver: unknown song", res("Not In Library") == .unknown)

// ---- Link against a fake ProPresenter (chunked streaming, like the real one)
final class FakePP {
    var port: UInt16 = 0
    private var listener: Int32 = -1
    private let lock = NSLock()
    private var streams: [Int32] = []
    var statusCode = 200
    var requests: [String] = []
    var lastBody = ""

    init() {
        listener = socket(AF_INET, SOCK_STREAM, 0)
        var yes: Int32 = 1; setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, 4)
        var addr = sockaddr_in(); addr.sin_family = sa_family_t(AF_INET); addr.sin_addr.s_addr = inet_addr("127.0.0.1"); addr.sin_port = 0
        _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        listen(listener, 8)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(listener, $0, &len) } }
        port = UInt16(bigEndian: addr.sin_port)
        Thread.detachNewThread { [self] in
            while true { let c = accept(listener, nil, nil); if c < 0 { return }; Thread.detachNewThread { [self] in handle(c) } }
        }
    }
    private func write(_ fd: Int32, _ s: String) { let d = Array(s.utf8); _ = Darwin.write(fd, d, d.count) }
    private func handle(_ fd: Int32) {
        var buf = [UInt8](repeating: 0, count: 8192); var req = ""
        while !(req.contains("\r\n\r\n")) { let n = read(fd, &buf, buf.count); if n <= 0 { close(fd); return }; req += String(decoding: buf[0..<n], as: UTF8.self) }
        // body (if any) may arrive with the headers; read until Content-Length satisfied
        if let r = req.range(of: "Content-Length: ", options: .caseInsensitive), let want = Int(req[r.upperBound...].prefix(while: { $0.isNumber })) {
            while (req.components(separatedBy: "\r\n\r\n").dropFirst().joined().utf8.count) < want { let n = read(fd, &buf, buf.count); if n <= 0 { break }; req += String(decoding: buf[0..<n], as: UTF8.self) }
        }
        let line = req.components(separatedBy: "\r\n").first ?? ""
        lock.lock(); requests.append(line)
        if line.hasPrefix("POST") { lastBody = req.components(separatedBy: "\r\n\r\n").dropFirst().joined() }      // only the subscribe request; the health check's GETs must not overwrite it
        lock.unlock()
        if line.hasPrefix("GET /v1/version") {
            let body = "{\"name\":\"ProPresenter\",\"major_version\":7,\"minor_version\":16,\"patch_version\":2}"
            write(fd, "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"); close(fd)
        } else if line.hasPrefix("POST /v1/status/updates") {
            if statusCode != 200 { write(fd, "HTTP/1.1 \(statusCode) Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); close(fd); return }
            write(fd, "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\n\r\n")
            lock.lock(); streams.append(fd); lock.unlock()
        } else { write(fd, "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); close(fd) }
    }
    func push(_ json: String) {
        let payload = json + "\r\n\r\n"
        lock.lock(); let s = streams; lock.unlock()
        for fd in s { write(fd, String(payload.utf8.count, radix: 16) + "\r\n" + payload + "\r\n") }
    }
    func dropStreams() { lock.lock(); let s = streams; streams = []; lock.unlock(); s.forEach { close($0) } }
    var streamCount: Int { lock.lock(); defer { lock.unlock() }; return streams.count }
}
func waitFor(_ secs: Double, _ cond: () -> Bool) -> Bool { let end = Date().addingTimeInterval(secs); while Date() < end { if cond() { return true }; Thread.sleep(forTimeInterval: 0.05) }; return cond() }

let fake = FakePP()
let sema = DispatchSemaphore(value: 0)
Task {
    let ver = await ProPresenterLink.fetchVersion(host: "127.0.0.1", port: Int(fake.port))
    check("Version check", ver == "ProPresenter 7.16.2", ver ?? "nil")
    check("Version check on a dead port returns nil, no crash", await ProPresenterLink.fetchVersion(host: "127.0.0.1", port: 9) == nil)
    sema.signal()
}
sema.wait()

final class Box: @unchecked Sendable { var cues: [CueEvent] = []; var states: [ProPresenterLink.State] = []; var raw: [String] = []; let l = NSLock() }
let box = Box()
let link = ProPresenterLink(host: "127.0.0.1", port: Int(fake.port))
link.onCue = { box.l.lock(); box.cues.append($0); box.l.unlock() }
link.onState = { box.l.lock(); box.states.append($0); box.l.unlock() }
link.onRaw = { box.l.lock(); box.raw.append($0); box.l.unlock() }
link.start()
let connected = waitFor(5) { fake.streamCount == 1 && box.states.contains(.connected) }
check("Link connects and subscribes", connected, "states: \(box.states)")
_ = waitFor(3) { !fake.lastBody.isEmpty }
let body = fake.lastBody.replacingOccurrences(of: "\\/", with: "/")
check("Subscription asks for the three transport layers", ProPresenterLink.endpoints.allSatisfy { body.contains($0) }, body)
fake.push(update("transport/audio/current", ["is_playing": true, "name": "Oceans", "duration": 301.5]))
check("Cue arrives from the stream", waitFor(3) { box.cues.count == 1 && box.cues[0].name == "Oceans" })
check("Raw messages are exposed for diagnostics", box.raw.contains { $0.contains("Oceans") })
fake.dropStreams()
check("Dropped connection is noticed and retried", waitFor(8) { fake.streamCount == 1 }, "reconnected")
fake.push(update("transport/audio/current", ["is_playing": true, "name": "Reckless Love"]))
check("Cues keep flowing after a reconnect", waitFor(3) { box.cues.count == 2 && box.cues[1].name == "Reckless Love" })
link.stop()
check("Stop is clean", box.states.last == .stopped)

let bad = FakePP(); bad.statusCode = 404
let link2 = ProPresenterLink(host: "127.0.0.1", port: Int(bad.port)); var failed2: String?
link2.onState = { if case .failed(let m) = $0 { failed2 = m } }
link2.start()
check("API not enabled (HTTP 404) is reported, not fatal", waitFor(5) { failed2 != nil }, failed2 ?? "")
link2.stop()
let link3 = ProPresenterLink(host: "127.0.0.1", port: 9); var failed3 = false
link3.onState = { if case .failed = $0 { failed3 = true } }
link3.start()
check("Unreachable ProPresenter is reported, not fatal", waitFor(8) { failed3 })
link3.stop()

print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
