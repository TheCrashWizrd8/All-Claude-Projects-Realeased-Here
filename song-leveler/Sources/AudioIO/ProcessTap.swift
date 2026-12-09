import AudioToolbox
import CoreAudio
import Foundation

/// Apps that Core Audio knows about (macOS 14.2+). Used to find ProPresenter.
public struct AudioProcessInfo {
    public let object: AudioObjectID
    public let pid: Int32
    public let bundleID: String
    public let playing: Bool
}

public enum AudioProcesses {
    private static var system: AudioObjectID { AudioObjectID(kAudioObjectSystemObject) }

    private static func u32(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32? {
        var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var v: UInt32 = 0; var sz = UInt32(4)
        return AudioObjectGetPropertyData(o, &a, 0, nil, &sz, &v) == noErr ? v : nil
    }
    private static func str(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> String? {
        var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var cf: Unmanaged<CFString>?; var sz = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(o, &a, 0, nil, &sz, &cf) == noErr, let c = cf else { return nil }
        return c.takeRetainedValue() as String
    }

    public static func all() -> [AudioProcessInfo] {
        guard #available(macOS 14.2, *) else { return [] }
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var sz: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &sz) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(sz) / 4)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &sz, &ids) == noErr else { return [] }
        return ids.map {
            AudioProcessInfo(object: $0, pid: Int32(u32($0, kAudioProcessPropertyPID) ?? 0), bundleID: str($0, kAudioProcessPropertyBundleID) ?? "",
                             playing: (u32($0, kAudioProcessPropertyIsRunningOutput) ?? 0) != 0)
        }
    }

    public static func matching(_ text: String) -> [AudioProcessInfo] {
        all().filter { $0.bundleID.localizedCaseInsensitiveContains(text) }
    }
}

public extension AudioDevices {
    /// A stand-in "device" meaning "capture ProPresenter's audio directly" (no virtual driver, no admin password).
    static let tapUIDPrefix = "tap:"
    static let tapID: AudioDeviceID = 0xFFFF_FFF0
    static let tapName = "ProPresenter (direct capture)"
    static var tapDevice: AudioDeviceInfo? {
        guard #available(macOS 14.2, *) else { return nil }
        return AudioDeviceInfo(id: tapID, name: tapName, uid: tapUIDPrefix + "propresenter", inputChannels: 2, outputChannels: 0, sampleRate: 48_000)
    }
}

/// Captures one app's audio with a Core Audio process tap and hands it to `sink` as interleaved stereo.
/// The tap is NEVER muting: ProPresenter keeps playing to its own output (the backup feed), and this is only a copy.
/// So a denied permission or a crash here can never silence anything.
@available(macOS 14.2, *)
public final class ProcessTapSource {
    public let match: String
    public private(set) var objects: [AudioObjectID] = []
    /// Audio callbacks so far (advances once per cycle even when the app is silent). Written on the audio thread.
    public private(set) var callbacks = 0
    /// [bufferCount, channels of buffer 0, 1, ...] from the first callback: shows how Core Audio laid the tap out.
    public let layout = UnsafeMutablePointer<UInt32>.allocate(capacity: 16)
    private let sink: (UnsafePointer<Float>, Int) -> Void
    private let maxFrames = 4096
    private let scratch: UnsafeMutablePointer<Float>
    private var tapID = AudioObjectID(kAudioObjectUnknown), aggID = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    private let lock = NSLock()
    private var cancelled = false, started = false

    public init(match: String, sink: @escaping (UnsafePointer<Float>, Int) -> Void) {
        self.match = match; self.sink = sink
        scratch = .allocate(capacity: maxFrames * 2)
        layout.initialize(repeating: 0, count: 16)
    }
    deinit { stop(); scratch.deallocate(); layout.deallocate() }

    /// Starts capturing. Setup runs on a background thread with a timeout, so a Core Audio call that never returns
    /// (seen on some Macs when the permission prompt can't be answered) can't freeze the app.
    public func start(clockDeviceUID: String, timeout: TimeInterval = 8) throws {
        let procs = AudioProcesses.matching(match)
        guard !procs.isEmpty else { throw TapError("\(match.capitalized) isn't playing audio yet. Open it and play something; Song Leveler connects by itself.") }
        objects = procs.map { $0.object }
        lock.lock(); cancelled = false; started = false; lock.unlock()
        let done = DispatchSemaphore(value: 0)
        var failure: String?
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            failure = setup(clockDeviceUID: clockDeviceUID)
            done.signal()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            lock.lock(); cancelled = true; lock.unlock()
            throw TapError("Audio capture didn't answer within \(Int(timeout)) s. Allow Song Leveler under System Settings → Privacy & Security → Screen & System Audio Recording, then press Start again.")
        }
        if let failure { throw TapError(failure) }
    }

    private func setup(clockDeviceUID: String) -> String? {
        let desc = CATapDescription(stereoMixdownOfProcesses: objects)
        desc.uuid = UUID(); desc.name = "Song Leveler"; desc.isPrivate = true
        desc.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        var st = AudioHardwareCreateProcessTap(desc, &tap)
        guard st == noErr else { return "Could not start audio capture (error \(st)). Check System Settings → Privacy & Security → Screen & System Audio Recording." }
        let dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Song Leveler capture", kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: clockDeviceUID, kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: clockDeviceUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        var agg = AudioObjectID(kAudioObjectUnknown)
        st = AudioHardwareCreateAggregateDevice(dict as CFDictionary, &agg)
        guard st == noErr else { AudioHardwareDestroyProcessTap(tap); return "Could not create the capture device (error \(st))." }
        var proc: AudioDeviceIOProcID?
        st = AudioDeviceCreateIOProcIDWithBlock(&proc, agg, nil) { [unowned self] _, inData, _, _, _ in handle(inData) }
        guard st == noErr, let proc else {
            AudioHardwareDestroyAggregateDevice(agg); AudioHardwareDestroyProcessTap(tap); return "Could not create the capture callback (error \(st))."
        }
        st = AudioDeviceStart(agg, proc)
        guard st == noErr else {
            AudioDeviceDestroyIOProcID(agg, proc); AudioHardwareDestroyAggregateDevice(agg); AudioHardwareDestroyProcessTap(tap)
            return "Could not start the capture device (error \(st))."
        }
        lock.lock()
        if cancelled {                                   // start() already gave up on us: undo everything
            lock.unlock()
            AudioDeviceStop(agg, proc); AudioDeviceDestroyIOProcID(agg, proc); AudioHardwareDestroyAggregateDevice(agg); AudioHardwareDestroyProcessTap(tap)
            return nil
        }
        tapID = tap; aggID = agg; ioProc = proc; started = true
        lock.unlock()
        return nil
    }

    public func stop() {
        lock.lock(); cancelled = true
        let (tap, agg, proc, was) = (tapID, aggID, ioProc, started)
        tapID = AudioObjectID(kAudioObjectUnknown); aggID = AudioObjectID(kAudioObjectUnknown); ioProc = nil; started = false
        lock.unlock()
        guard was, let proc else { return }
        AudioDeviceStop(agg, proc); AudioDeviceDestroyIOProcID(agg, proc)
        AudioHardwareDestroyAggregateDevice(agg); AudioHardwareDestroyProcessTap(tap)
    }

    /// True when ProPresenter has a new audio process we aren't tapping (it was restarted), or every tapped one is gone.
    public func needsRestart() -> Bool {
        let now = Set(AudioProcesses.matching(match).map { $0.object })
        if now.isEmpty { return false }
        let mine = Set(objects)
        return !now.isSubset(of: mine) || mine.isDisjoint(with: now)
    }

    private func handle(_ inData: UnsafePointer<AudioBufferList>) {
        callbacks &+= 1
        let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData))
        if callbacks == 1 {
            layout[0] = UInt32(ins.count)
            for (i, b) in ins.enumerated() where i < 15 { layout[i + 1] = b.mNumberChannels }
        }
        // The tap's stereo mixdown is the last stream: one interleaved 2-channel buffer, or two mono buffers.
        if let last = ins.last, last.mNumberChannels == 2, let p = last.mData?.assumingMemoryBound(to: Float.self) {
            var left = Int(last.mDataByteSize) / 8, off = 0
            while left > 0 {
                let n = min(left, maxFrames)
                sink(p + off * 2, n); off += n; left -= n
            }
        } else if ins.count >= 2, let l = ins[ins.count - 2].mData?.assumingMemoryBound(to: Float.self),
                  let r = ins[ins.count - 1].mData?.assumingMemoryBound(to: Float.self) {
            var left = Int(min(ins[ins.count - 2].mDataByteSize, ins[ins.count - 1].mDataByteSize)) / 4, off = 0
            while left > 0 {
                let n = min(left, maxFrames)
                for i in 0..<n { scratch[2 * i] = l[off + i]; scratch[2 * i + 1] = r[off + i] }
                sink(scratch, n); off += n; left -= n
            }
        }
    }

    public var layoutDescription: String {
        let n = Int(layout[0]); if n == 0 { return "no callback yet" }
        return "\(n) buffer(s), channels " + (0..<min(n, 15)).map { String(layout[$0 + 1]) }.joined(separator: ",")
    }
}

public struct TapError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    public var errorDescription: String? { message }
}
