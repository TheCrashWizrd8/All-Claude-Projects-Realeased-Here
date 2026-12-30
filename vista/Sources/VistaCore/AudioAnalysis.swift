import Foundation

/// What one audio source sounds like right now. Every value is 0…1.
public struct AudioFeatures: Equatable, Sendable {
    public var level: Float = 0      // overall loudness
    public var bass: Float = 0       // below ~150 Hz: kick, bass guitar, organ pedals
    public var mid: Float = 0        // ~300 Hz–2.5 kHz: voices, keys, guitars
    public var treble: Float = 0     // above ~3 kHz: cymbals, sibilance, shimmer
    public var beat: Float = 0       // jumps to 1 on a detected beat, then fades over ~0.25 s
    public var onset: Float = 0      // how sudden the latest change in bass was
    public var bpm: Float = 0        // tempo estimate (0 = unknown)
    public var active = false        // above the silence gate
    public init() {}

    public func value(_ f: AudioFeature) -> Float {
        switch f {
        case .level: level; case .bass: bass; case .mid: mid; case .treble: treble; case .beat: beat; case .onset: onset
        }
    }
}

public enum AudioFeature: String, CaseIterable, Codable, Sendable {
    case level, bass, mid, treble, beat, onset
    public var label: String {
        switch self {
        case .level: "Level"; case .bass: "Bass"; case .mid: "Mid"; case .treble: "Treble"; case .beat: "Beat"; case .onset: "Onset"
        }
    }
}

/// RBJ cookbook biquad, transposed direct form II.
public struct Biquad: Sendable {
    var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    var z1: Float = 0, z2: Float = 0

    public enum Kind: Sendable { case lowpass, highpass }
    public init(_ kind: Kind, freq: Double, q: Double = 0.7071, sampleRate: Double) {
        let w = 2 * Double.pi * min(freq, sampleRate * 0.45) / sampleRate
        let cw = cos(w), alpha = sin(w) / (2 * q)
        let a0 = 1 + alpha
        switch kind {
        case .lowpass:
            b0 = Float((1 - cw) / 2 / a0); b1 = Float((1 - cw) / a0); b2 = b0
        case .highpass:
            b0 = Float((1 + cw) / 2 / a0); b1 = Float(-(1 + cw) / a0); b2 = b0
        }
        a1 = Float(-2 * cw / a0); a2 = Float((1 - alpha) / a0)
    }
    @inline(__always) public mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

/// Learns the recent loud and quiet points of one signal (in dB) and maps it to 0…1 between them, so a quiet
/// acoustic set and a full band both move the scene. Adapts quickly to louder, slowly to quieter.
public struct AutoRange: Sendable {
    var peak: Float = -30
    var floor: Float = -60
    public var minimumSpan: Float = 18          // never stretch less than this many dB to full scale
    public init() {}

    public mutating func map(_ db: Float, dt: Float, adapt: Bool) -> Float {
        if adapt {
            if db > peak { peak += (db - peak) * min(1, dt / 0.3) }           // catch up in ~0.3 s
            else { peak += (db - peak) * min(1, dt / 12) }                    // let go over ~12 s
            if db < floor { floor += (db - floor) * min(1, dt / 2) }
            else { floor += (db - floor) * min(1, dt / 30) }
            floor = min(floor, peak - minimumSpan)
        }
        let span = max(peak - floor, minimumSpan)
        return min(max((db - (peak - span)) / span, 0), 1)
    }
}

/// Turns raw samples from one source into `AudioFeatures`. Real-time safe: no allocation, no locks.
public struct AudioAnalyzer: Sendable {
    public let sampleRate: Double
    public var gainDB: Float = 0                  // operator trim before analysis
    public var gateDB: Float = -55                // below this the source counts as silent
    public var autoRange = true
    public var beatSensitivity: Float = 0.5       // 0 = only strong beats, 1 = everything

    public private(set) var features = AudioFeatures()

    private var lpBass: Biquad, lpBass2: Biquad
    private var hpMid: Biquad, lpMid: Biquad
    private var hpTreble: Biquad
    private var sumAll: Double = 0, sumBass: Double = 0, sumMid: Double = 0, sumTreble: Double = 0
    private var n = 0
    private let hop: Int
    private var rangeLevel = AutoRange(), rangeBass = AutoRange(), rangeMid = AutoRange(), rangeTreble = AutoRange()
    private var bassAvg: Float = -60, lastBassDB: Float = -60
    private var sinceBeat: Double = 10
    private var elapsed: Double = 0
    private var intervals: (Double, Double, Double, Double, Double, Double, Double, Double) = (0, 0, 0, 0, 0, 0, 0, 0)
    private var intervalCount = 0
    private var cachedBPM: Float = 0
    private var smooth = AudioFeatures()

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        lpBass = Biquad(.lowpass, freq: 150, sampleRate: sampleRate)
        lpBass2 = Biquad(.lowpass, freq: 150, sampleRate: sampleRate)
        hpMid = Biquad(.highpass, freq: 300, sampleRate: sampleRate)
        lpMid = Biquad(.lowpass, freq: 2500, sampleRate: sampleRate)
        hpTreble = Biquad(.highpass, freq: 3000, sampleRate: sampleRate)
        hop = max(64, Int(sampleRate / 100))      // features update 100 times a second
    }

    /// Feeds mono samples.
    public mutating func process(_ samples: UnsafeBufferPointer<Float>) {
        let g = powf(10, gainDB / 20)
        for raw in samples {
            let x = raw.isFinite ? raw * g : 0
            let b = lpBass2.process(lpBass.process(x))
            let m = lpMid.process(hpMid.process(x))
            let t = hpTreble.process(x)
            sumAll += Double(x * x); sumBass += Double(b * b); sumMid += Double(m * m); sumTreble += Double(t * t)
            n += 1
            if n >= hop { finishHop() }
        }
    }

    public mutating func process(_ samples: [Float]) {
        samples.withUnsafeBufferPointer { process($0) }
    }

    private static func db(_ sumSquares: Double, _ n: Int) -> Float {
        let rms = sqrt(sumSquares / Double(max(n, 1)))
        return Float(20 * log10(max(rms, 1e-9)))
    }

    private mutating func finishHop() {
        let dt = Float(Double(n) / sampleRate)
        let dbAll = Self.db(sumAll, n), dbBass = Self.db(sumBass, n), dbMid = Self.db(sumMid, n), dbTreble = Self.db(sumTreble, n)
        sumAll = 0; sumBass = 0; sumMid = 0; sumTreble = 0
        elapsed += Double(dt); sinceBeat += Double(dt)
        n = 0

        let active = dbAll > gateDB
        var f = AudioFeatures()
        f.active = active
        if autoRange {
            f.level = rangeLevel.map(dbAll, dt: dt, adapt: active)
            f.bass = rangeBass.map(dbBass, dt: dt, adapt: active)
            f.mid = rangeMid.map(dbMid, dt: dt, adapt: active)
            f.treble = rangeTreble.map(dbTreble, dt: dt, adapt: active)
        } else {
            // Fixed scale: -60 dBFS → 0, 0 dBFS → 1
            func fixed(_ d: Float) -> Float { min(max((d + 60) / 60, 0), 1) }
            f.level = fixed(dbAll); f.bass = fixed(dbBass); f.mid = fixed(dbMid); f.treble = fixed(dbTreble)
        }
        if !active { f.level = 0; f.bass = 0; f.mid = 0; f.treble = 0 }

        // Onset: how far the bass jumped above its recent average, in dB.
        let rise = dbBass - bassAvg
        let jump = dbBass - lastBassDB
        bassAvg += (dbBass - bassAvg) * min(1, dt / 0.4)
        lastBassDB = dbBass
        f.onset = active ? min(max((rise - 1) / 9, 0), 1) : 0
        let threshold: Float = 8 - 5 * min(max(beatSensitivity, 0), 1)       // dB above average
        var beatNow = false
        if active && rise > threshold && jump > 1.5 && sinceBeat > 0.22 {
            beatNow = true
            noteInterval(sinceBeat)
            sinceBeat = 0
        }
        f.beat = beatNow ? 1 : smooth.beat * expf(-dt / 0.12)
        f.bpm = sinceBeat < 3 ? cachedBPM : 0

        // Light smoothing so 100 Hz updates don't flicker the picture (modulation adds its own on top).
        let k = min(1, dt / 0.05)
        smooth.level += (f.level - smooth.level) * k
        smooth.bass += (f.bass - smooth.bass) * k
        smooth.mid += (f.mid - smooth.mid) * k
        smooth.treble += (f.treble - smooth.treble) * k
        smooth.onset = max(f.onset, smooth.onset * expf(-dt / 0.08))
        smooth.beat = f.beat
        smooth.bpm = f.bpm
        smooth.active = active
        features = smooth
    }

    private mutating func noteInterval(_ s: Double) {
        guard s < 2 else { return }
        let slot = intervalCount % 8
        withUnsafeMutableBytes(of: &intervals) { $0.bindMemory(to: Double.self)[slot] = s }
        intervalCount += 1
        cachedBPM = estimateBPM()
    }

    /// Median of the last 8 beat intervals, folded into 70–180 BPM. Fixed-size, no allocation.
    private func estimateBPM() -> Float {
        guard intervalCount >= 4 else { return 0 }
        var sorted = intervals
        let count = min(intervalCount, 8)
        return withUnsafeMutableBytes(of: &sorted) { raw -> Float in
            let a = raw.bindMemory(to: Double.self)
            for i in 1..<count { var j = i; while j > 0 && a[j - 1] > a[j] { a.swapAt(j - 1, j); j -= 1 } }
            let median = a[count / 2]
            guard median > 0 else { return 0 }
            var bpm = 60 / median
            while bpm < 70 { bpm *= 2 }
            while bpm > 180 { bpm /= 2 }
            return Float(bpm)
        }
    }
}
