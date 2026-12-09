import AudioToolbox
import CoreAudio
import CShim
import Foundation

/// Two AUHAL units (input device -> lock-free ring -> output device).
/// DSP runs in the output render callback, which is also where the watchdog heartbeat is written.
/// Nothing on the audio threads allocates, locks, logs or touches the network.
public final class AudioEngine {
    /// Called on the audio thread with the stereo input; modify in place. Must not allocate or lock.
    public var render: ((UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>, Int) -> Void)?
    public private(set) var sampleRate: Double
    private var inUnit: AudioUnit?, outUnit: AudioUnit?
    private var ring: OpaquePointer?
    private var inBuf: UnsafeMutablePointer<Float>
    private var scratchL: UnsafeMutablePointer<Float>, scratchR: UnsafeMutablePointer<Float>
    private var tmp: UnsafeMutablePointer<Float>
    private let maxFrames = 4096
    private var heartbeat: UnsafeMutablePointer<cs_heartbeat>?
    public private(set) var renderCount = 0         // advances every output cycle; the supervisor uses it to spot a dead stream
    public private(set) var underruns = 0           // written on the audio thread, read by the UI (benign race)
    public var onError: ((String) -> Void)?
    private var tapObject: AnyObject?               // a ProcessTapSource when the input is direct capture of ProPresenter
    public var usesTap: Bool { tapObject != nil }
    public var tapCallbackCount: Int { if #available(macOS 14.2, *), let t = tapObject as? ProcessTapSource { return t.callbacks }; return 0 }
    public var tapNeedsRestart: Bool { if #available(macOS 14.2, *), let t = tapObject as? ProcessTapSource { return t.needsRestart() }; return false }
    public var tapLayout: String { if #available(macOS 14.2, *), let t = tapObject as? ProcessTapSource { return t.layoutDescription }; return "" }
    public var heartbeatPointer: UnsafeMutablePointer<cs_heartbeat>? { heartbeat }

    /// - Parameter heartbeatName: shared-memory name to create and beat on every render cycle (the app does; the watchdog doesn't).
    public init(sampleRate: Double = 48_000, heartbeatName: String? = nil) {
        self.sampleRate = sampleRate
        inBuf = .allocate(capacity: maxFrames * 2); scratchL = .allocate(capacity: maxFrames)
        scratchR = .allocate(capacity: maxFrames); tmp = .allocate(capacity: maxFrames * 2)
        if let n = heartbeatName { heartbeat = cs_heartbeat_open(n, 1) }
    }
    deinit { stop(); inBuf.deallocate(); scratchL.deallocate(); scratchR.deallocate(); tmp.deallocate() }

    // MARK: start/stop

    /// - Parameters: outputChannelOffset: first device output channel (0 = ch 1/2, 2 = ch 3/4 ...).
    public func start(input: AudioDeviceInfo, output: AudioDeviceInfo, outputChannelOffset: Int, bufferFrames: UInt32) throws {
        stop()
        if input.sampleRate != output.sampleRate || output.sampleRate != 48_000 {
            onError?("Sample rates differ: in \(Int(input.sampleRate)) Hz, out \(Int(output.sampleRate)) Hz (want 48000). Set them in Audio MIDI Setup.")
        }
        sampleRate = output.sampleRate
        ring = cs_ring_create(8192)

        let wantTap = input.uid.hasPrefix(AudioDevices.tapUIDPrefix)
        outUnit = try makeUnit(device: output.id, input: false)
        if !wantTap { inUnit = try makeUnit(device: input.id, input: true) }

        var fmt = AudioStreamBasicDescription(mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1,
            mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        try check(AudioUnitSetProperty(outUnit!, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmt, UInt32(MemoryLayout.size(ofValue: fmt))), "output format")
        if !wantTap { try check(AudioUnitSetProperty(inUnit!, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &fmt, UInt32(MemoryLayout.size(ofValue: fmt))), "input format") }

        // Route our 2 channels to the chosen device channels.
        var map = [Int32](repeating: -1, count: max(output.outputChannels, 2))
        for i in 0..<2 where outputChannelOffset + i < map.count { map[outputChannelOffset + i] = Int32(i) }
        try check(AudioUnitSetProperty(outUnit!, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 0, &map, UInt32(map.count * 4)), "channel map")

        var frames = bufferFrames
        AudioUnitSetProperty(outUnit!, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &frames, 4)
        if !wantTap { AudioUnitSetProperty(inUnit!, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &frames, 4) }

        let me = Unmanaged.passUnretained(self).toOpaque()
        var inCB = AURenderCallbackStruct(inputProc: { ref, flags, ts, bus, n, _ in
            Unmanaged<AudioEngine>.fromOpaque(ref).takeUnretainedValue().capture(flags, ts, bus, n)
        }, inputProcRefCon: me)
        if !wantTap { try check(AudioUnitSetProperty(inUnit!, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &inCB, UInt32(MemoryLayout.size(ofValue: inCB))), "input callback") }
        var outCB = AURenderCallbackStruct(inputProc: { ref, _, _, _, n, io in
            Unmanaged<AudioEngine>.fromOpaque(ref).takeUnretainedValue().render(n, io!)
        }, inputProcRefCon: me)
        try check(AudioUnitSetProperty(outUnit!, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &outCB, UInt32(MemoryLayout.size(ofValue: outCB))), "render callback")

        if let h = heartbeat { cs_heartbeat_set_error(h, 0) }
        if !wantTap { try check(AudioUnitInitialize(inUnit!), "init input") }
        try check(AudioUnitInitialize(outUnit!), "init output")
        if !wantTap { try check(AudioOutputUnitStart(inUnit!), "start input") }
        try check(AudioOutputUnitStart(outUnit!), "start output")
        if wantTap {
            guard #available(macOS 14.2, *) else { throw NSError(domain: "AudioEngine", code: -2, userInfo: [NSLocalizedDescriptionKey: "Direct capture needs macOS 14.2 or later."]) }
            let src = ProcessTapSource(match: String(input.uid.dropFirst(AudioDevices.tapUIDPrefix.count))) { [unowned self] p, n in
                if let ring = self.ring { _ = cs_ring_write(ring, p, UInt32(n)) }
            }
            do { try src.start(clockDeviceUID: output.uid) } catch { stop(); throw error }
            tapObject = src
        }
    }

    public func stop() {
        if let h = heartbeat { cs_heartbeat_set_error(h, 100) }   // 100 = stopped on purpose, no failover
        for u in [inUnit, outUnit] { if let u { AudioOutputUnitStop(u); AudioUnitUninitialize(u); AudioComponentInstanceDispose(u) } }
        inUnit = nil; outUnit = nil
        if #available(macOS 14.2, *), let t = tapObject as? ProcessTapSource { t.stop() }
        tapObject = nil
        if let r = ring { cs_ring_destroy(r); ring = nil }
    }

    // MARK: helpers

    private func check(_ s: OSStatus, _ what: String) throws {
        if s != noErr { throw NSError(domain: "AudioEngine", code: Int(s), userInfo: [NSLocalizedDescriptionKey: "\(what) failed (\(s))"]) }
    }

    private func makeUnit(device: AudioDeviceID, input: Bool) throws -> AudioUnit {
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let comp = AudioComponentFindNext(nil, &desc) else { throw NSError(domain: "AudioEngine", code: -1) }
        var unit: AudioUnit?
        try check(AudioComponentInstanceNew(comp, &unit), "new unit")
        var on: UInt32 = 1, off: UInt32 = 0
        var inFlag: UInt32 = input ? on : off, outFlag: UInt32 = input ? off : on
        try check(AudioUnitSetProperty(unit!, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &inFlag, 4), "enable input")
        try check(AudioUnitSetProperty(unit!, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &outFlag, 4), "enable output")
        var dev = device
        try check(AudioUnitSetProperty(unit!, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &dev, 4), "select device")
        return unit!
    }

    // MARK: audio thread

    private func capture(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ ts: UnsafePointer<AudioTimeStamp>, _ bus: UInt32, _ n: UInt32) -> OSStatus {
        guard let inUnit, n <= maxFrames else { return noErr }
        var abl = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: n * 8, mData: inBuf))
        let s = AudioUnitRender(inUnit, flags, ts, 1, n, &abl)
        if s == noErr, let ring { _ = cs_ring_write(ring, inBuf, n) }
        return s
    }

    private func render(_ n: UInt32, _ io: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let frames = Int(n)
        guard frames <= maxFrames, let ring, let buf = UnsafeMutableAudioBufferListPointer(io).first, let out = buf.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
        if let h = heartbeat { cs_heartbeat_beat(h) }
        renderCount &+= 1
        let got = Int(cs_ring_read(ring, tmp, UInt32(frames)))
        if got < frames { underruns += 1; for i in (got * 2)..<(frames * 2) { tmp[i] = 0 } }
        for i in 0..<frames { scratchL[i] = tmp[2 * i]; scratchR[i] = tmp[2 * i + 1] }
        render?(scratchL, scratchR, frames)
        for i in 0..<frames {
            var l = scratchL[i], r = scratchR[i]
            if !l.isFinite || !r.isFinite || abs(l) > 4 || abs(r) > 4 {   // never emit NaN or runaway level to the desk
                if let h = heartbeat { cs_heartbeat_set_error(h, 2) }
                l = 0; r = 0
            }
            out[2 * i] = l; out[2 * i + 1] = r
        }
        return noErr
    }
}
