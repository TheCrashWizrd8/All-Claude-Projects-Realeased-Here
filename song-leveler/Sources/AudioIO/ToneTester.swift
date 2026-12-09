import AudioToolbox
import CoreAudio
import Foundation

/// Plays a quiet test tone on one pair of an interface's outputs so you can see which M32 channel it reaches.
/// Hard-capped at -12 dBFS because it goes to a real desk. Never used while the leveler is running.
public final class ToneTester {
    public static let maxLevelDB = -12.0
    public static let defaultLevelDB = -30.0

    final class Tone { var phase = 0.0, freq = 1000.0, amp = 0.0, target = 0.0, sr = 48_000.0 }
    private let tone = Tone()
    private var unit: AudioUnit?
    private var channelCount = 2

    public init() {}
    deinit { stop() }

    public static func frequency(forPair pair: Int) -> Double { 1000 * pow(1.25, Double(pair)) }   // each pair a different pitch

    public func start(device: AudioDeviceInfo) throws {
        stop()
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let comp = AudioComponentFindNext(nil, &desc) else { throw ToneError("No audio output component.") }
        var u: AudioUnit?
        guard AudioComponentInstanceNew(comp, &u) == noErr, let unit = u else { throw ToneError("Could not open the audio output.") }
        var off: UInt32 = 0, on: UInt32 = 1, dev = device.id
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &off, 4)
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &on, 4)
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &dev, 4)
        let sr = device.sampleRate > 0 ? device.sampleRate : 48_000
        tone.sr = sr; tone.amp = 0; tone.target = 0
        var fmt = AudioStreamBasicDescription(mSampleRate: sr, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmt, UInt32(MemoryLayout.size(ofValue: fmt)))
        var cb = AURenderCallbackStruct(inputProc: { ref, _, _, _, n, io in
            let t = Unmanaged<Tone>.fromOpaque(ref).takeUnretainedValue()
            guard let out = UnsafeMutableAudioBufferListPointer(io!).first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            for i in 0..<Int(n) {
                t.amp += (t.target - t.amp) * 0.002                          // ~10 ms fade, no clicks
                let v = Float(t.amp * sin(t.phase)); t.phase += 2 * .pi * t.freq / t.sr
                if t.phase > 2 * .pi { t.phase -= 2 * .pi }
                out[2 * i] = v; out[2 * i + 1] = v
            }
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(tone).toOpaque())
        AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, UInt32(MemoryLayout.size(ofValue: cb)))
        guard AudioUnitInitialize(unit) == noErr else { AudioComponentInstanceDispose(unit); throw ToneError("Could not prepare \(device.name).") }
        channelCount = max(device.outputChannels, 2)
        self.unit = unit
        route(pair: 0)
        guard AudioOutputUnitStart(unit) == noErr else { stop(); throw ToneError("Could not start \(device.name).") }
    }

    private func route(pair: Int) {
        guard let unit else { return }
        var map = [Int32](repeating: -1, count: channelCount)
        if 2 * pair + 1 < channelCount { map[2 * pair] = 0; map[2 * pair + 1] = 1 }
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 0, &map, UInt32(map.count * 4))
    }

    /// pair 0 = outputs 1-2, 1 = 3-4, ...
    public func play(pair: Int, levelDB: Double = ToneTester.defaultLevelDB) {
        route(pair: pair)
        tone.freq = Self.frequency(forPair: pair)
        tone.target = pow(10, min(Self.maxLevelDB, levelDB) / 20)
    }

    public func silence() { tone.target = 0 }

    public func stop() {
        tone.target = 0
        if let u = unit { AudioOutputUnitStop(u); AudioUnitUninitialize(u); AudioComponentInstanceDispose(u) }
        unit = nil
    }
}

public struct ToneError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    public var errorDescription: String? { message }
}
