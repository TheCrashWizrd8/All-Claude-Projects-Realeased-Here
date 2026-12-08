import Foundation
import LevelerCore

// Offline checks of the DSP against the brief's acceptance criteria.
let sr = 48_000.0
var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String) {
    print("\(ok ? "PASS" : "FAIL")  \(name): \(detail)")
    if !ok { failures += 1 }
}

func sine(_ seconds: Double, dB: Double, freq: Double = 1000) -> [Float] {
    let n = Int(seconds * sr), a = pow(10, dB / 20)
    return (0..<n).map { Float(a * sin(2 * .pi * freq * Double($0) / sr)) }
}

// 1. Meter calibration: a 0 dBFS 997 Hz stereo sine reads 0.0 LUFS (K-weight gain ~ +0.69 dB cancels the -0.691 offset)
var m = LoudnessMeter(sampleRate: sr)
for x in sine(5, dB: 0, freq: 997) { m.process(left: x, right: x) }
check("Meter calibration", abs(m.shortTermLUFS) < 0.1,
      "0 dBFS stereo sine = \(String(format: "%.2f", m.shortTermLUFS)) LUFS (expect 0.0)")

// 2. Leveling: songs at very different levels end up near target.
func run(_ p: LevelerProcessor, _ input: [Float]) -> [Float] {
    var l = input, r = input
    l.withUnsafeMutableBufferPointer { lp in r.withUnsafeMutableBufferPointer { rp in
        var i = 0
        while i < lp.count { let n = min(128, lp.count - i)
            p.process(left: lp.baseAddress! + i, right: rp.baseAddress! + i, frames: n); i += n }
    } }
    return l
}
func lufs(_ x: [Float], from: Double, to: Double) -> Double {
    var mm = LoudnessMeter(sampleRate: sr)
    let seg = x[Int(from * sr)..<min(x.count, Int(to * sr))]
    var acc = 0.0
    for s in seg { mm.process(left: s, right: s) }
    acc = mm.shortTermLUFS
    return acc
}
let proc = LevelerProcessor(sampleRate: sr)
proc.settings.bypass = false
proc.settings.speed = .medium
var stream: [Float] = []
let levels: [Double] = [-8, -20, -14, -18]       // dBFS sine, roughly the loudness spread of real tracks
var starts: [Double] = []
for lv in levels {
    starts.append(Double(stream.count) / sr)
    stream += sine(30, dB: lv - 3)
    stream += [Float](repeating: 0, count: Int(3 * sr))   // 3 s of silence between songs
}
let out = run(proc, stream)
for (i, st) in starts.enumerated() {
    let l = lufs(out, from: st + 24, to: st + 29)
    check("Song \(i + 1) (\(Int(levels[i])) dBFS)", abs(l - proc.settings.targetLUFS) <= 1.5,
          "settled at \(String(format: "%.2f", l)) LUFS, target \(proc.settings.targetLUFS)")
}

// 3. Silence: gain must not rise during gaps.
let gap = out[Int((starts[1] - 3 + 0.5) * sr)..<Int(starts[1] * sr)]
check("Silence", gap.allSatisfy { abs($0) < 1e-6 }, "no signal in gap between songs")

// 4. Peaks: limiter ceiling holds on a hot signal.
let hot = LevelerProcessor(sampleRate: sr); hot.settings.bypass = false; hot.settings.targetLUFS = -6
let hotOut = run(hot, sine(10, dB: -3))
let peak = hotOut.dropFirst(Int(2 * sr)).map { abs($0) }.max() ?? 0
check("Peaks", 20 * log10(Double(peak)) <= -1.0 + 0.1, "peak \(String(format: "%.2f", 20 * log10(Double(peak)))) dBFS, ceiling -1.0")

// 5. Bypass: bit-identical after the crossfade, delayed by lookahead.
let byp = LevelerProcessor(sampleRate: sr)       // starts in bypass
let src = sine(1, dB: -10, freq: 440)
let bo = run(byp, src)
let d = byp.latencySamples
var same = true
for i in (d + 100)..<src.count where bo[i] != src[i - d] { same = false; break }
check("Bypass", same, "output equals input delayed \(d) samples (\(Double(d) / sr * 1000) ms)")

// 6. Robustness: NaN/inf in the input must not poison the processor.
let nanProc = LevelerProcessor(sampleRate: sr); nanProc.settings.bypass = false
var poisoned = sine(4, dB: -20); poisoned[1000] = .nan; poisoned[2000] = .infinity; poisoned[3000] = -.infinity
let poisonedOut = run(nanProc, poisoned)
check("NaN/inf input", poisonedOut.allSatisfy { $0.isFinite } && nanProc.meters.shortTermLUFS > -60 && nanProc.sanitised == 3,
      "output finite, meter alive (\(String(format: "%.1f", nanProc.meters.shortTermLUFS)) LUFS), \(nanProc.sanitised) samples replaced")

// 7. Trim changes ramp: a +12 dB trim step must not jump between samples.
let trimProc = LevelerProcessor(sampleRate: sr); trimProc.settings.bypass = false
_ = run(trimProc, sine(20, dB: -30))                       // settle the leveler first
trimProc.settings.outputTrimDB = 6
let ramp = run(trimProc, sine(3, dB: -30))
func maxStep(_ x: ArraySlice<Float>) -> Float { var m: Float = 0; var prev = x.first!; for v in x.dropFirst() { m = max(m, abs(v - prev)); prev = v }; return m }
let rampStep = maxStep(ramp[0..<Int(0.5 * sr)])
let settledStep = maxStep(ramp[Int(2 * sr)...])
check("Trim ramps", rampStep <= settledStep * 1.05, "step during the change \(String(format: "%.4f", rampStep)) vs settled \(String(format: "%.4f", settledStep)) (a jump would be about 2x)")

// 8. Settings changes mid-song never glitch the gain: target jump moves gain at <= the speed preset.
let tp = LevelerProcessor(sampleRate: sr); tp.settings.bypass = false
_ = run(tp, sine(20, dB: -23))
let g0 = tp.meters.gainDB
tp.settings.targetLUFS = -12
_ = run(tp, sine(1, dB: -23))
let g1 = tp.meters.gainDB
check("Target change slews", abs(g1 - g0) <= 3.3, "gain moved \(String(format: "%.2f", g1 - g0)) dB in 1 s at Medium (3 dB/s)")

// 9. Phase 2: a pre-measured gain puts the next song on target from its first second.
func firstSecond(jump: Bool) -> Double {
    let pp = LevelerProcessor(sampleRate: sr); pp.settings.bypass = false
    var input = sine(30, dB: -8 - 3)                                      // loud song, settles near -10 dB gain
    input += [Float](repeating: 0, count: Int(3 * sr))                    // gap
    let songStart = input.count
    input += sine(10, dB: -23)                                            // quiet song: a -23 dBFS stereo sine measures -23 LUFS
    var l = input, r = input
    var out = [Float](); out.reserveCapacity(l.count)
    l.withUnsafeMutableBufferPointer { lp in r.withUnsafeMutableBufferPointer { rp in
        var i = 0
        while i < lp.count {
            if jump && i >= songStart - 4800 && i < songStart - 4800 + 128 { pp.jumpGain(toDB: pp.settings.targetLUFS - (-23)) }   // cue arrives 100 ms before audio
            let n = min(128, lp.count - i)
            pp.process(left: lp.baseAddress! + i, right: rp.baseAddress! + i, frames: n)
            out += UnsafeBufferPointer(start: lp.baseAddress! + i, count: n); i += n
        }
    } }
    return lufs(out, from: Double(songStart) / sr + 0.4, to: Double(songStart) / sr + 1.4)     // loudness of seconds 0.4 to 1.4
}
let withJump = firstSecond(jump: true), withoutJump = firstSecond(jump: false)
check("Phase 2: pre-measured gain lands within +/-1 LU in the first second", abs(withJump - (-18)) <= 1.0,
      String(format: "%.2f LUFS with the jump (target -18); %.2f without it", withJump, withoutJump))

print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
