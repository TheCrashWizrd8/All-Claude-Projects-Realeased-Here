import AudioToolbox
import CoreAudio
import Foundation
import VistaCore

/// Something that delivers mono samples to an analyzer.
protocol AudioCapture: AnyObject {
    var sampleRate: Double { get }
    func start() throws
    func stop()
}

struct CaptureError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

/// Mixes chosen channels to mono into a preallocated scratch buffer. Real-time safe.
final class MonoMixer {
    let maxFrames = 8192
    let scratch: UnsafeMutablePointer<Float>
    var channels: [Int]          // 0-based, empty = all
    init(channels: [Int]) {
        self.channels = channels
        scratch = .allocate(capacity: maxFrames)
        scratch.initialize(repeating: 0, count: maxFrames)
    }
    deinit { scratch.deallocate() }

    /// Returns the number of frames mixed into `scratch`.
    func mix(_ list: UnsafeMutableAudioBufferListPointer) -> Int {
        var frames = Int.max
        for b in list where b.mNumberChannels > 0 {
            frames = min(frames, Int(b.mDataByteSize) / 4 / Int(b.mNumberChannels))
        }
        if frames == Int.max || frames <= 0 { return 0 }
        frames = min(frames, maxFrames)
        for i in 0..<frames { scratch[i] = 0 }
        var used = 0
        var base = 0
        for b in list {
            let n = Int(b.mNumberChannels)
            defer { base += n }
            guard n > 0, let p = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for c in 0..<n {
                let global = base + c
                if !channels.isEmpty && !channels.contains(global) { continue }
                used += 1
                for i in 0..<frames { scratch[i] += p[i * n + c] }
            }
        }
        if used > 1 {
            let g = 1 / Float(used)
            for i in 0..<frames { scratch[i] *= g }
        }
        return used > 0 ? frames : 0
    }
}

/// Listens to any macOS input device through a Core Audio IOProc.
final class DeviceCapture: AudioCapture {
    let uid: String
    let sampleRate: Double
    private let deviceID: AudioDeviceID
    private var proc: AudioDeviceIOProcID?
    private let mixer: MonoMixer
    private let sink: (UnsafeBufferPointer<Float>) -> Void

    init(uid: String, channels: [Int], sink: @escaping (UnsafeBufferPointer<Float>) -> Void) throws {
        guard let d = AudioDevices.device(uid: uid) else { throw CaptureError("That audio input isn't connected.") }
        self.uid = uid; deviceID = d.id; sampleRate = d.sampleRate; self.sink = sink
        mixer = MonoMixer(channels: channels.map { $0 - 1 }.filter { $0 >= 0 && $0 < d.inputChannels })
    }

    func start() throws {
        let m = mixer, s = sink
        var p: AudioDeviceIOProcID?
        var st = AudioDeviceCreateIOProcIDWithBlock(&p, deviceID, nil) { _, inData, _, _, _ in
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData))
            let n = m.mix(list)
            if n > 0 { s(UnsafeBufferPointer(start: m.scratch, count: n)) }
        }
        guard st == noErr, let p else { throw CaptureError("Couldn't open the audio input (error \(st)). Check System Settings → Privacy & Security → Microphone.") }
        st = AudioDeviceStart(deviceID, p)
        guard st == noErr else {
            AudioDeviceDestroyIOProcID(deviceID, p)
            throw CaptureError("Couldn't start the audio input (error \(st)). Check System Settings → Privacy & Security → Microphone.")
        }
        proc = p
    }

    func stop() {
        guard let p = proc else { return }
        AudioDeviceStop(deviceID, p)
        AudioDeviceDestroyIOProcID(deviceID, p)
        proc = nil
    }
    deinit { stop() }
}

/// A steady test beat with a pad, so Vista moves before any audio is connected.
final class DemoCapture: AudioCapture {
    let sampleRate: Double = 48_000
    var bpm: Double
    private var timer: DispatchSourceTimer?
    private var phase = 0
    private let block = 480
    private let buf: UnsafeMutablePointer<Float>
    private let sink: (UnsafeBufferPointer<Float>) -> Void
    private let queue = DispatchQueue(label: "vista.demo-audio", qos: .userInitiated)

    init(bpm: Double, sink: @escaping (UnsafeBufferPointer<Float>) -> Void) {
        self.bpm = max(40, min(200, bpm)); self.sink = sink
        buf = .allocate(capacity: 480)
    }
    deinit { stop(); buf.deallocate() }

    func start() throws {
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }
    func stop() { timer?.cancel(); timer = nil }

    private func tick() {
        let period = Int(sampleRate * 60 / bpm)
        for i in 0..<block {
            let n = phase + i
            let t = Double(n % period) / sampleRate
            let kick = exp(-t * 16) * sin(2 * .pi * (52 + 70 * exp(-t * 28)) * t)
            let barT = Double(n % (period * 4)) / sampleRate
            let swell = 0.5 + 0.5 * sin(2 * .pi * barT / (Double(period * 4) / sampleRate))
            let pad = 0.06 * swell * (sin(2 * .pi * 220 * Double(n) / sampleRate) + 0.6 * sin(2 * .pi * 330 * Double(n) / sampleRate))
            let hat = (n % (period / 2)) < 600 ? 0.03 * Double.random(in: -1...1) : 0
            buf[i] = Float(0.45 * kick + pad + hat)
        }
        phase += block
        if phase > 1_000_000_000 { phase = 0 }
        sink(UnsafeBufferPointer(start: buf, count: block))
    }
}

/// Captures one app's playback (ProPresenter) with a Core Audio process tap. Never mutes the app: this is a copy.
/// Adapted from Song Leveler's ProcessTapSource.
@available(macOS 14.2, *)
final class ProcessTapCapture: AudioCapture {
    let match: String
    let sampleRate: Double = 48_000
    private var tapID = AudioObjectID(kAudioObjectUnknown), aggID = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    private(set) var objects: [AudioObjectID] = []
    private let mixer = MonoMixer(channels: [])
    private let sink: (UnsafeBufferPointer<Float>) -> Void
    private let lock = NSLock()
    private var cancelled = false

    init(match: String, sink: @escaping (UnsafeBufferPointer<Float>) -> Void) { self.match = match; self.sink = sink }
    deinit { stop() }

    func start() throws {
        let procs = AudioProcesses.matching(match)
        guard !procs.isEmpty else { throw CaptureError("\(match) isn't playing audio yet. Open it; Vista connects by itself.") }
        objects = procs.map(\.object)
        guard let clock = AudioDevices.defaultOutputUID() else { throw CaptureError("No audio output device to follow.") }
        lock.lock(); cancelled = false; lock.unlock()
        let done = DispatchSemaphore(value: 0)
        var failure: String?
        DispatchQueue.global(qos: .userInitiated).async { [self] in failure = setup(clockDeviceUID: clock); done.signal() }
        if done.wait(timeout: .now() + 8) == .timedOut {
            lock.lock(); cancelled = true; lock.unlock()
            throw CaptureError("Audio capture didn't answer. Allow Vista under System Settings → Privacy & Security → Screen & System Audio Recording.")
        }
        if let failure { throw CaptureError(failure) }
    }

    private func setup(clockDeviceUID: String) -> String? {
        let desc = CATapDescription(stereoMixdownOfProcesses: objects)
        desc.uuid = UUID(); desc.name = "Vista"; desc.isPrivate = true
        desc.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        var st = AudioHardwareCreateProcessTap(desc, &tap)
        guard st == noErr else { return "Couldn't capture \(match) (error \(st)). Check System Settings → Privacy & Security → Screen & System Audio Recording." }
        let dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Vista capture", kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: clockDeviceUID, kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: clockDeviceUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        var agg = AudioObjectID(kAudioObjectUnknown)
        st = AudioHardwareCreateAggregateDevice(dict as CFDictionary, &agg)
        guard st == noErr else { AudioHardwareDestroyProcessTap(tap); return "Couldn't create the capture device (error \(st))." }
        let m = mixer, s = sink
        var proc: AudioDeviceIOProcID?
        st = AudioDeviceCreateIOProcIDWithBlock(&proc, agg, nil) { _, inData, _, _, _ in
            // The tap's stereo mixdown is the last stream(s); mixing everything to mono is fine for analysis.
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData))
            let n = m.mix(list)
            if n > 0 { s(UnsafeBufferPointer(start: m.scratch, count: n)) }
        }
        guard st == noErr, let proc else {
            AudioHardwareDestroyAggregateDevice(agg); AudioHardwareDestroyProcessTap(tap); return "Couldn't create the capture callback (error \(st))."
        }
        st = AudioDeviceStart(agg, proc)
        guard st == noErr else {
            AudioDeviceDestroyIOProcID(agg, proc); AudioHardwareDestroyAggregateDevice(agg); AudioHardwareDestroyProcessTap(tap)
            return "Couldn't start the capture device (error \(st))."
        }
        lock.lock()
        if cancelled {
            lock.unlock()
            AudioDeviceStop(agg, proc); AudioDeviceDestroyIOProcID(agg, proc); AudioHardwareDestroyAggregateDevice(agg); AudioHardwareDestroyProcessTap(tap)
            return nil
        }
        tapID = tap; aggID = agg; ioProc = proc
        lock.unlock()
        return nil
    }

    func stop() {
        lock.lock(); cancelled = true
        let (tap, agg, proc) = (tapID, aggID, ioProc)
        tapID = AudioObjectID(kAudioObjectUnknown); aggID = AudioObjectID(kAudioObjectUnknown); ioProc = nil
        lock.unlock()
        guard let proc else { return }
        AudioDeviceStop(agg, proc); AudioDeviceDestroyIOProcID(agg, proc)
        AudioHardwareDestroyAggregateDevice(agg); AudioHardwareDestroyProcessTap(tap)
    }

    /// True when the app restarted (new audio process) so the tap must be rebuilt.
    func needsRestart() -> Bool {
        let now = Set(AudioProcesses.matching(match).map(\.object))
        if now.isEmpty { return false }
        return !now.isSubset(of: Set(objects))
    }
}
