import Foundation

/// Direct-form-I biquad.
struct Biquad {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

    init() {}
    init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        self.b0 = b0; self.b1 = b1; self.b2 = b2; self.a1 = a1; self.a2 = a2
    }

    @inline(__always)
    mutating func process(_ x: Double) -> Double {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

/// ITU-R BS.1770 K-weighting: high-shelf (head model) then RLB high-pass.
/// Coefficients are derived for any sample rate (reference values are for 48 kHz).
struct KWeighting {
    var shelf: Biquad
    var highpass: Biquad

    init(sampleRate fs: Double) {
        // Stage 1: high shelf
        let f0 = 1681.974450955533, G = 3.999843853973347, Q = 0.7071752369554196
        var K = tan(Double.pi * f0 / fs)
        let Vh = pow(10.0, G / 20.0), Vb = pow(Vh, 0.4996667741545416)
        var a0 = 1.0 + K / Q + K * K
        shelf = Biquad(
            b0: (Vh + Vb * K / Q + K * K) / a0,
            b1: 2.0 * (K * K - Vh) / a0,
            b2: (Vh - Vb * K / Q + K * K) / a0,
            a1: 2.0 * (K * K - 1.0) / a0,
            a2: (1.0 - K / Q + K * K) / a0)
        // Stage 2: RLB high-pass
        let f1 = 38.13547087602444, Q2 = 0.5003270373238773
        K = tan(Double.pi * f1 / fs)
        a0 = 1.0 + K / Q2 + K * K
        highpass = Biquad(
            b0: 1.0, b1: -2.0, b2: 1.0,
            a1: 2.0 * (K * K - 1.0) / a0,
            a2: (1.0 - K / Q2 + K * K) / a0)
    }

    @inline(__always)
    mutating func process(_ x: Double) -> Double { highpass.process(shelf.process(x)) }
}
