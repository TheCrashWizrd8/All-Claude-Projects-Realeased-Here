import Foundation

/// Stereo BS.1770 loudness meter. Feeds 100 ms blocks of K-weighted mean-square
/// into a ring so momentary (400 ms) and short-term (3 s) values are cheap to read.
/// Allocation-free after init, safe to call from the audio thread.
public struct LoudnessMeter {
    private var kl: KWeighting, kr: KWeighting
    private let blockLen: Int
    private var blockCount = 0
    private var acc = 0.0
    private var ring: [Double]          // mean-square per 100 ms block, 30 blocks = 3 s
    private var ringPos = 0
    private var filled = 0

    public private(set) var momentaryLUFS = -120.0
    public private(set) var shortTermLUFS = -120.0
    /// Loudness of the most recently completed 100 ms block.
    public private(set) var lastBlockLUFS = -120.0

    public init(sampleRate: Double) {
        kl = KWeighting(sampleRate: sampleRate)
        kr = KWeighting(sampleRate: sampleRate)
        blockLen = Int(sampleRate * 0.1)
        ring = [Double](repeating: 0, count: 30)
    }

    public static func lufs(fromMeanSquare ms: Double) -> Double {
        ms > 1e-12 ? -0.691 + 10.0 * log10(ms) : -120.0
    }

    @inline(__always)
    @discardableResult
    public mutating func process(left: Float, right: Float) -> Bool {
        let l = kl.process(Double(left)), r = kr.process(Double(right))
        acc += l * l + r * r
        blockCount += 1
        if blockCount >= blockLen {
            ring[ringPos] = acc / Double(blockLen)
            ringPos = (ringPos + 1) % ring.count
            filled = min(filled + 1, ring.count)
            acc = 0; blockCount = 0
            lastBlockLUFS = Self.lufs(fromMeanSquare: ring[(ringPos - 1 + ring.count) % ring.count])
            update()
            return true
        }
        return false
    }

    private mutating func update() {
        func mean(last n: Int) -> Double {
            let n = min(n, filled); if n == 0 { return 0 }
            var s = 0.0
            for i in 1...n { s += ring[(ringPos - i + ring.count) % ring.count] }
            return s / Double(n)
        }
        momentaryLUFS = Self.lufs(fromMeanSquare: mean(last: 4))
        shortTermLUFS = Self.lufs(fromMeanSquare: mean(last: 30))
    }

    /// Forget the short-term history (used at a new song) but keep filter state.
    public mutating func clearHistory() {
        for i in ring.indices { ring[i] = 0 }
        filled = 0; ringPos = 0; acc = 0; blockCount = 0
        momentaryLUFS = -120; shortTermLUFS = -120
    }
}

/// Gated integrated loudness (ITU-R BS.1770-4): 400 ms windows every 100 ms,
/// absolute gate -70 LUFS, relative gate -10 LU. Used for offline file measurement.
public struct IntegratedLoudnessMeter {
    private var kl: KWeighting, kr: KWeighting
    private let hop: Int
    private var acc = 0.0, count = 0
    private var blocks: [Double] = []          // mean-square per 100 ms hop
    public private(set) var peak: Float = 0

    public init(sampleRate: Double) {
        kl = KWeighting(sampleRate: sampleRate); kr = KWeighting(sampleRate: sampleRate)
        hop = Int(sampleRate * 0.1)
    }

    public mutating func process(left: Float, right: Float) {
        peak = max(peak, abs(left), abs(right))
        let l = kl.process(Double(left)), r = kr.process(Double(right))
        acc += l * l + r * r; count += 1
        if count == hop { blocks.append(acc / Double(hop)); acc = 0; count = 0 }
    }

    /// nil when the audio is shorter than one 400 ms window or entirely below the absolute gate.
    public func integratedLUFS() -> Double? {
        guard blocks.count >= 4 else { return nil }
        var windows: [Double] = []
        for j in 0...(blocks.count - 4) { windows.append((blocks[j] + blocks[j+1] + blocks[j+2] + blocks[j+3]) / 4) }
        func lufs(_ ms: Double) -> Double { LoudnessMeter.lufs(fromMeanSquare: ms) }
        let abs = windows.filter { lufs($0) > -70 }
        guard !abs.isEmpty else { return nil }
        let threshold = lufs(abs.reduce(0, +) / Double(abs.count)) - 10
        let rel = abs.filter { lufs($0) > threshold }
        guard !rel.isEmpty else { return nil }
        return lufs(rel.reduce(0, +) / Double(rel.count))
    }
}
