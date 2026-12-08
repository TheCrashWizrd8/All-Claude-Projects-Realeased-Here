import Foundation

public enum SpeedPreset: String, CaseIterable, Identifiable, Codable {
    case slow = "Slow", medium = "Medium", fast = "Fast"
    public var id: String { rawValue }
    public var dBPerSecond: Double {
        switch self { case .slow: return 1; case .medium: return 3; case .fast: return 6 }
    }
}

/// User-facing settings. Plain value, written from the UI thread and read on the audio
/// thread (word-sized fields; a torn read between fields is harmless for these controls).
public struct LevelerSettings: Codable {
    public var targetLUFS = -18.0
    public var maxBoostDB = 9.0
    public var maxCutDB = 12.0
    public var speed = SpeedPreset.medium
    public var holdZoneLU = 1.0
    public var gateLUFS = -45.0
    public var newSongSilenceSeconds = 2.0
    public var newSongFastSeconds = 5.0
    public var newSongFastDBPerSecond = 10.0
    public var limiterCeilingDB = -1.0
    public var inputTrimDB = 0.0
    public var outputTrimDB = 0.0
    public var bypass = true            // safe default: start in bypass
    public init() {}
}

public struct LevelerMeters {
    public var inputPeak: Float = 0, outputPeak: Float = 0
    public var momentaryLUFS = -120.0, shortTermLUFS = -120.0
    public var gainDB = 0.0, limiterReductionDB = 0.0
    public var silent = true
    public var songCount = 0
    public init() {}
}

/// trim -> K-weighted loudness -> stereo-linked leveler -> limiter -> trim, with a
/// click-free (50 ms) bypass crossfade. Dry path is delayed by the limiter lookahead so
/// bypass is bit-identical to the input, just 5 ms late.
public final class LevelerProcessor {
    public var settings = LevelerSettings()
    public private(set) var meters = LevelerMeters()

    private let sr: Double
    private var meter: LoudnessMeter
    private var limiter: Limiter
    private var dryL: [Float], dryR: [Float]
    private var dryPos = 0

    private var gainDB = 0.0
    private var smoothedBypass = 1.0            // 1 = fully bypassed
    private let bypassStep: Double
    private var silentSeconds = 0.0
    private var fastRemaining = 0.0
    private var wasSilent = true
    private var peakIn: Float = 0, peakOut: Float = 0
    private var peakDecay = 0
    private var pendingJumpDB = Double.nan       // set from any thread, applied on the audio thread at the next buffer
    private var suppressSeconds = 0.0            // after a pre-measured jump: ignore the (stale) live measurement for this long
    private var inTrimNow: Float = 1, outTrimNow: Float = 1       // ramped so a trim change never jumps
    public private(set) var sanitised = 0                          // count of non-finite input samples replaced

    public init(sampleRate: Double = 48_000) {
        sr = sampleRate
        meter = LoudnessMeter(sampleRate: sampleRate)
        limiter = Limiter(sampleRate: sampleRate)
        dryL = [Float](repeating: 0, count: limiter.lookahead); dryR = dryL
        bypassStep = 1.0 / (sampleRate * 0.05)
    }

    public var latencySamples: Int { limiter.lookahead }

    /// In-place processing of a stereo buffer. Audio-thread safe.
    public func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        let s = settings
        applyPendingJump(s)
        let inTrimTarget = Float(pow(10.0, s.inputTrimDB / 20)), outTrimTarget = Float(pow(10.0, s.outputTrimDB / 20))
        let trimCoef = Float(1 - exp(-1 / (sr * 0.03)))            // ~100 ms to settle
        limiter.ceilingDB = s.limiterCeilingDB
        let bypassTarget = s.bypass ? 1.0 : 0.0

        for i in 0..<frames {
            var rawL = left[i], rawR = right[i]
            // A single NaN would poison the filters and meter permanently; replace and count it.
            if !rawL.isFinite || !rawR.isFinite { rawL = 0; rawR = 0; sanitised += 1 }
            inTrimNow += (inTrimTarget - inTrimNow) * trimCoef; outTrimNow += (outTrimTarget - outTrimNow) * trimCoef
            let inTrim = inTrimNow, outTrim = outTrimNow
            let inL = rawL * inTrim, inR = rawR * inTrim
            peakIn = max(peakIn, abs(rawL), abs(rawR))

            // measure, and update the leveler once per 100 ms block
            if meter.process(left: inL, right: inR) { controlUpdate(s) }

            // gain slews every sample toward the target set in controlUpdate
            let dg = targetGainDB - gainDB
            gainDB += max(-rateDBPerSample, min(rateDBPerSample, dg))
            let g = Float(pow(10.0, gainDB / 20))
            let (lL, lR) = limiter.process(left: inL * g, right: inR * g)

            // delayed dry for bypass
            let dL = dryL[dryPos], dR = dryR[dryPos]
            dryL[dryPos] = rawL; dryR[dryPos] = rawR
            dryPos = (dryPos + 1) % dryL.count

            if smoothedBypass < bypassTarget { smoothedBypass = min(bypassTarget, smoothedBypass + bypassStep) }
            else if smoothedBypass > bypassTarget { smoothedBypass = max(bypassTarget, smoothedBypass - bypassStep) }

            let b = Float(smoothedBypass)
            let oL = b >= 1 ? dL : (b <= 0 ? lL * outTrim : lL * outTrim * (1 - b) + dL * b)
            let oR = b >= 1 ? dR : (b <= 0 ? lR * outTrim : lR * outTrim * (1 - b) + dR * b)
            left[i] = oL; right[i] = oR
            peakOut = max(peakOut, abs(oL), abs(oR))
        }

        peakDecay += frames
        if peakDecay > Int(sr * 0.05) {            // publish meters ~20x/sec
            meters.inputPeak = peakIn; meters.outputPeak = peakOut
            meters.momentaryLUFS = meter.momentaryLUFS; meters.shortTermLUFS = meter.shortTermLUFS
            meters.gainDB = gainDB; meters.limiterReductionDB = limiter.reductionDB
            meters.silent = wasSilent
            peakIn = 0; peakOut = 0; peakDecay = 0
        }
    }

    /// Runs every 100 ms: decides the desired gain, the slew rate, silence and new-song logic.
    private func controlUpdate(_ s: LevelerSettings) {
        let dt = 0.1
        let silent = meter.lastBlockLUFS < s.gateLUFS
        if silent {
            silentSeconds += dt
        } else {
            if silentSeconds >= s.newSongSilenceSeconds {          // audio resumed after real silence
                meter.clearHistory()
                fastRemaining = s.newSongFastSeconds
                meters.songCount += 1
            }
            silentSeconds = 0
        }
        wasSilent = silent
        if silent {
            if suppressSeconds <= 0 { slew(to: gainDB, rate: 0, dt: dt) }      // gate: freeze gain, never boost silence
            return
        }
        if suppressSeconds > 0 { suppressSeconds -= dt; return }           // pre-measured gain applied: let the new song's own window fill first

        let loudness = meter.shortTermLUFS
        guard loudness > -119 else { return }
        let desired = min(s.maxBoostDB, max(-s.maxCutDB, s.targetLUFS - loudness))
        let outputLoudness = loudness + gainDB
        var rate = s.speed.dBPerSecond
        if fastRemaining > 0 { rate = s.newSongFastDBPerSecond; fastRemaining -= dt }
        if abs(outputLoudness - s.targetLUFS) <= s.holdZoneLU && fastRemaining <= 0 { rate = 0 }   // hold zone
        slew(to: desired, rate: rate, dt: dt)
    }

    /// Control sets a target and a rate; the audio loop ramps the gain per sample (no stair-steps).
    private var targetGainDB = 0.0, rateDBPerSample = 0.0
    private func slew(to target: Double, rate: Double, dt: Double) {
        targetGainDB = target
        rateDBPerSample = rate / sr
    }

    /// Apply a pre-measured gain for a song that is about to play (phase 2). Safe from any thread: the audio thread
    /// picks it up at the next buffer, ramps there quickly (no click), forgets the previous song's loudness, and for
    /// the next 3 s of actual audio lets the pre-measured value stand before the live leveler resumes small corrections.
    public func jumpGain(toDB db: Double) { pendingJumpDB = db }

    private func applyPendingJump(_ s: LevelerSettings) {
        let v = pendingJumpDB
        guard !v.isNaN else { return }
        pendingJumpDB = .nan
        let g = min(s.maxBoostDB, max(-s.maxCutDB, v))
        meter.clearHistory()
        targetGainDB = g; rateDBPerSample = 120 / sr          // reaches +/-9 dB in about 75 ms
        fastRemaining = 0; suppressSeconds = 3.0; silentSeconds = 0
        meters.songCount += 1
    }
}
