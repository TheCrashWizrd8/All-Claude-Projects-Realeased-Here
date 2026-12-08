import Foundation
import LevelerCore
import LibraryKit

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") { print("\(ok ? "PASS" : "FAIL")  \(name)\(detail.isEmpty ? "" : ": " + detail)"); if !ok { failures += 1 } }

/// 16-bit stereo 48 kHz WAV from a closure sample(t) -> value in -1...1
func writeWAV(_ url: URL, seconds: Double, _ f: (Double) -> Double) {
    let n = Int(seconds * 48_000)
    var d = Data()
    func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
    func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
    d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + n * 4)); d.append("WAVEfmt ".data(using: .ascii)!)
    u32(16); u16(1); u16(2); u32(48_000); u32(48_000 * 4); u16(4); u16(16)
    d.append("data".data(using: .ascii)!); u32(UInt32(n * 4))
    var pcm = [Int16](repeating: 0, count: n * 2)
    for i in 0..<n { let v = Int16(max(-1, min(1, f(Double(i) / 48_000))) * 32767); pcm[2*i] = v; pcm[2*i+1] = v }
    pcm.withUnsafeBytes { d.append(contentsOf: $0) }
    try! d.write(to: url)
}
func sine(_ dB: Double) -> (Double) -> Double { let a = pow(10, dB / 20); return { a * sin(2 * .pi * 1000 * $0) } }

let root = FileManager.default.temporaryDirectory.appendingPathComponent("lib-check-\(getpid())")
let media = root.appendingPathComponent("media"); try! FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }

writeWAV(media.appendingPathComponent("loud.wav"), seconds: 6, sine(-8))
writeWAV(media.appendingPathComponent("quiet.wav"), seconds: 6, sine(-20))
// 4 s of tone then 20 s of near-silence: gating must ignore the silence.
writeWAV(media.appendingPathComponent("gated.wav"), seconds: 24) { $0 < 4 ? sine(-14)($0) : 0.00001 * sin(2 * .pi * 300 * $0) }
try! "not audio".write(to: media.appendingPathComponent("broken.mp3"), atomically: true, encoding: .utf8)
try! "ignore me".write(to: media.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)

let cache = root.appendingPathComponent("cache.json")
var lib = LoudnessLibrary(cacheURL: cache)
let p1 = lib.scan(folders: [media])
check("Scan finds media only", p1.total == 4, "\(p1.total) media files (txt ignored)")
check("Scan measures good files, flags broken", p1.measured == 3 && p1.failed == 1, "measured \(p1.measured), failed \(p1.failed)")
let loud = lib.entry(forPath: media.appendingPathComponent("loud.wav").path)?.lufs ?? -999
let quiet = lib.entry(forPath: media.appendingPathComponent("quiet.wav").path)?.lufs ?? -999
let gated = lib.entry(forPath: media.appendingPathComponent("gated.wav").path)?.lufs ?? -999
check("Loudness accurate: -8 dBFS sine", abs(loud - (-8)) < 0.1, String(format: "%.2f LUFS", loud))
check("Loudness accurate: -20 dBFS sine", abs(quiet - (-20)) < 0.1, String(format: "%.2f LUFS", quiet))
check("Gating ignores long silence", abs(gated - (-14)) < 0.2, String(format: "%.2f LUFS (tone was -14, 20 s of silence after it)", gated))
let g = lib.gainDB(forPath: media.appendingPathComponent("loud.wav").path, target: -18, maxBoost: 9, maxCut: 12)
check("Gain = target - measured", g != nil && abs(g! - (-10)) < 0.1, String(format: "%.2f dB", g ?? 0))
let limited = lib.gainDB(forPath: media.appendingPathComponent("quiet.wav").path, target: -5, maxBoost: 9, maxCut: 12)
check("Gain is limited to max boost", limited == 9, "wanted +15, got \(limited ?? 0)")
check("Unknown file gives no gain", lib.gainDB(forPath: "/nope.wav", target: -18, maxBoost: 9, maxCut: 12) == nil)

// Cache: reload from disk, rescan must not re-measure; rename must still hit; edit must re-measure.
lib = LoudnessLibrary(cacheURL: cache)
check("Cache persisted", lib.count == 3, "\(lib.count) entries reloaded")
let p2 = lib.scan(folders: [media])
check("Rescan uses cache", p2.cached == 3 && p2.measured == 0, "cached \(p2.cached), measured \(p2.measured)")
try! FileManager.default.moveItem(at: media.appendingPathComponent("quiet.wav"), to: media.appendingPathComponent("renamed.wav"))
let p3 = lib.scan(folders: [media])
check("Renamed file still hits cache", p3.measured == 0 && abs((lib.entry(forPath: media.appendingPathComponent("renamed.wav").path)?.lufs ?? 0) + 20) < 0.1)
writeWAV(media.appendingPathComponent("loud.wav"), seconds: 6, sine(-11))
let p4 = lib.scan(folders: [media])
let reloud = lib.entry(forPath: media.appendingPathComponent("loud.wav").path)?.lufs ?? -999
check("Edited file is re-measured", p4.measured == 1 && abs(reloud - (-11)) < 0.1, String(format: "now %.2f LUFS", reloud))

print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
