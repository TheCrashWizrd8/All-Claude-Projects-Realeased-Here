import CShim
import Darwin

/// Audio-thread state machine for layer 1. Everything here is allocation-free and lock-free.
/// modes: 0 standby (silence), 1 waiting for the app to be stopped, 2 ramping in, 3 passthrough, 4 ramping out
public final class Standby {
    public var heartbeat: UnsafeMutablePointer<cs_heartbeat>?      // set from the main thread once the app has created it
    public let failFlag = cs_flag_create()!      // reason code; set by audio thread (heartbeat) or watcher (silent feed)
    public let killedFlag = cs_flag_create()!    // watcher -> audio: app is stopped, safe to open the passthrough
    public let returnFlag = cs_flag_create()!    // UI -> audio: fade the passthrough out
    public let returnedFlag = cs_flag_create()!  // audio -> UI: fade finished
    /// Master switch. 0 = OFF: the audio thread outputs silence, ignores every failure signal and never leaves standby.
    public let armedFlag = cs_flag_create()!
    public var appIsLive: Bool { detector.armed }
    public private(set) var mode = 0
    private var detector = HeartbeatDetector()
    private var gain: Float = 0
    private let rampIn: Float, rampOut: Float
    private var waitStart = 0.0
    private var tb = mach_timebase_info_data_t()

    public init(sampleRate: Double) {
        rampIn = 1 / Float(sampleRate * 0.005)       // 5 ms silence -> unity
        rampOut = 1 / Float(sampleRate * 0.020)      // 20 ms fade out
        mach_timebase_info(&tb)
    }

    @inline(__always) private func now() -> Double { Double(mach_absolute_time()) * Double(tb.numer) / Double(tb.denom) / 1e9 }

    public func process(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        let t = now()
        if cs_flag_load(armedFlag) == 0 {                   // OFF: do nothing at all
            mode = 0; gain = 0
            detector.disarm(now: t, counter: heartbeat.map { cs_heartbeat_read($0) } ?? 0)
            for i in 0..<n { l[i] = 0; r[i] = 0 }
            return
        }
        if mode == 0 {
            if let h = heartbeat {
                let reason = detector.update(counter: cs_heartbeat_read(h), error: cs_heartbeat_error(h), now: t)
                if reason != .none { cs_flag_store(failFlag, Int32(reason.rawValue)) }
            }
            if cs_flag_load(failFlag) != 0 { mode = 1; waitStart = t }
        }
        if mode == 1 && (cs_flag_load(killedFlag) == 1 || t - waitStart > 0.003) { mode = 2 }   // never wait longer than 3 ms
        if mode == 3 && cs_flag_load(returnFlag) == 1 { mode = 4 }

        switch mode {
        case 2, 3, 4:
            for i in 0..<n {
                if mode == 2 { gain += rampIn; if gain >= 1 { gain = 1; mode = 3 } }
                else if mode == 4 {
                    gain -= rampOut
                    if gain <= 0 { gain = 0; mode = 0; detector.disarm(now: t, counter: heartbeat.map { cs_heartbeat_read($0) } ?? 0)
                        cs_flag_store(returnedFlag, 1) }
                }
                l[i] *= gain; r[i] *= gain
            }
        default:
            for i in 0..<n { l[i] = 0; r[i] = 0 }
        }
    }
}
