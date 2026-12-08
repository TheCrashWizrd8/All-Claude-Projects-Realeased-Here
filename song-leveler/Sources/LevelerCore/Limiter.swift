import Foundation

/// Lookahead peak limiter (stereo-linked). Window-min of required gain, smoothed by a
/// box filter of the same length (guarantees no overshoot), then a slower release.
/// Adds `lookahead` samples of latency. Allocation-free after init.
public struct Limiter {
    public let lookahead: Int
    public var ceilingDB: Double = -1.0
    public private(set) var reductionDB = 0.0

    private var dl: [Float], dr: [Float]       // delayed audio
    private var req: [Double]                  // required gain per sample
    private var box: [Double]                  // window-min output history for box average
    private var pos = 0
    private var boxSum = 0.0
    private var rel = 1.0
    private let relCoef: Double
    private var p1 = (l: Float(0), r: Float(0), l2: Float(0), r2: Float(0), l3: Float(0), r3: Float(0))

    public init(sampleRate: Double, lookaheadMS: Double = 5.0, releaseMS: Double = 80.0) {
        lookahead = max(2, Int(sampleRate * lookaheadMS / 1000.0))
        dl = [Float](repeating: 0, count: lookahead); dr = dl
        req = [Double](repeating: 1, count: lookahead)
        box = [Double](repeating: 1, count: lookahead)
        boxSum = Double(lookahead)
        relCoef = 1.0 - exp(-1.0 / (sampleRate * releaseMS / 1000.0))
    }

    @inline(__always)
    public mutating func process(left: Float, right: Float) -> (Float, Float) {
        // inter-sample estimate between previous and current sample (4-point midpoint interpolation)
        let ml = (-p1.l3 + 9 * p1.l2 + 9 * p1.l - left) / 16
        let mr = (-p1.r3 + 9 * p1.r2 + 9 * p1.r - right) / 16
        p1.l3 = p1.l2; p1.l2 = p1.l; p1.l = left
        p1.r3 = p1.r2; p1.r2 = p1.r; p1.r = right
        let pk = Double(max(max(abs(left), abs(right)), max(abs(ml), abs(mr))))
        let ceiling = pow(10.0, ceilingDB / 20.0)
        let g = pk > ceiling ? ceiling / pk : 1.0

        // delayed audio out
        let outL = dl[pos], outR = dr[pos]
        dl[pos] = left; dr[pos] = right
        req[pos] = g

        // window min over the lookahead
        var m = 1.0
        for v in req where v < m { m = v }

        // box average of window-min
        boxSum += m - box[pos]
        box[pos] = m
        let avg = boxSum / Double(lookahead)

        // slower release, never above the guaranteed-safe average
        rel = avg < rel ? avg : rel + (avg - rel) * relCoef
        let gain = min(avg, rel)
        pos = (pos + 1) % lookahead

        reductionDB = gain < 1 ? -20 * log10(gain) : 0
        return (outL * Float(gain), outR * Float(gain))
    }
}
