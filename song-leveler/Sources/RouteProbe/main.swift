import AudioIO
import AudioToolbox
import CoreAudio
import Foundation

// RouteProbe: plays a quiet tone on chosen output channel pairs of an audio interface, one pair at a time,
// so you can see on the M32 where each pair actually arrives (Test 1 of the Focusrite spike).
//
//   RouteProbe --list
//   RouteProbe --device "Scarlett" --sequence            # pairs 1-2, 3-4, 5-6, ... one at a time
//   RouteProbe --device "Scarlett" --pair 3              # only channels 3-4
//   Options: --level -30 (dBFS, default -30, never above -12)  --seconds 5  --freq 1000

setvbuf(stdout, nil, _IOLBF, 0)
var args = Array(CommandLine.arguments.dropFirst())
func opt(_ name: String) -> String? { if let i = args.firstIndex(of: name), i + 1 < args.count { return args[i + 1] }; return nil }
func flag(_ name: String) -> Bool { args.contains(name) }

let devices = AudioDevices.all()
if flag("--list") || opt("--device") == nil {
    print("Output devices:")
    for d in devices where d.outputChannels > 0 { print("  \(d.name)  (\(d.outputChannels) out, \(Int(d.sampleRate)) Hz)") }
    print("\nUsage: RouteProbe --device \"<part of name>\" [--sequence | --pair N] [--level -30] [--seconds 5]")
    exit(0)
}
guard let dev = devices.first(where: { $0.outputChannels > 0 && $0.name.localizedCaseInsensitiveContains(opt("--device")!) }) else {
    print("No output device matches '\(opt("--device")!)'. Run with --list."); exit(1)
}
let level = min(-12.0, Double(opt("--level") ?? "-30") ?? -30)          // hard cap: this goes to a real desk
let seconds = max(1.0, min(30.0, Double(opt("--seconds") ?? "5") ?? 5))
let baseFreq = Double(opt("--freq") ?? "1000") ?? 1000
let pairCount = dev.outputChannels / 2
let pairs: [Int] = flag("--sequence") ? Array(0..<pairCount) : [max(0, (Int(opt("--pair") ?? "1") ?? 1) - 1)]
if pairs.contains(where: { $0 >= pairCount }) { print("\(dev.name) has only \(dev.outputChannels) output channels."); exit(1) }

print("""
RouteProbe on '\(dev.name)' (\(dev.outputChannels) outputs, \(Int(dev.sampleRate)) Hz)
Tone level \(level) dBFS, \(Int(seconds)) s per pair. Each pair gets a different pitch so you can tell them apart.
BEFORE YOU START: mute or pull down the M32 channels you are testing, or make sure no one is listening on a live PA.
For each pair below, note on the M32 which channel's meter moves and whether anything ELSE moves too.
""")

// ---- output-only AUHAL unit
var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
guard let comp = AudioComponentFindNext(nil, &desc) else { print("No HAL output component"); exit(1) }
var unitOpt: AudioUnit?; AudioComponentInstanceNew(comp, &unitOpt)
let unit = unitOpt!
var off: UInt32 = 0, on: UInt32 = 1, devID = dev.id
AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &off, 4)
AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &on, 4)
AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &devID, 4)
let sr = dev.sampleRate > 0 ? dev.sampleRate : 48_000
var fmt = AudioStreamBasicDescription(mSampleRate: sr, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
    mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmt, UInt32(MemoryLayout.size(ofValue: fmt)))

final class Tone { var phase = 0.0; var freq = 1000.0; var amp = 0.0; var target = 0.0; let sr: Double
    init(sr: Double) { self.sr = sr } }
let tone = Tone(sr: sr)
let ctx = Unmanaged.passRetained(tone).toOpaque()
var cb = AURenderCallbackStruct(inputProc: { ref, _, _, _, n, io in
    let t = Unmanaged<Tone>.fromOpaque(ref).takeUnretainedValue()
    let out = UnsafeMutableAudioBufferListPointer(io!)[0].mData!.assumingMemoryBound(to: Float.self)
    for i in 0..<Int(n) {
        t.amp += (t.target - t.amp) * 0.002                                  // ~10 ms fade in/out, no clicks
        let v = Float(t.amp * sin(t.phase)); t.phase += 2 * .pi * t.freq / t.sr
        if t.phase > 2 * .pi { t.phase -= 2 * .pi }
        out[2 * i] = v; out[2 * i + 1] = v
    }
    return noErr
}, inputProcRefCon: ctx)
AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, UInt32(MemoryLayout.size(ofValue: cb)))
AudioUnitInitialize(unit)

func route(pair: Int) {            // send our 2 channels to device channels (2*pair, 2*pair+1), silence elsewhere
    var map = [Int32](repeating: -1, count: dev.outputChannels)
    map[2 * pair] = 0; map[2 * pair + 1] = 1
    AudioUnitSetProperty(unit, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 0, &map, UInt32(map.count * 4))
}
signal(SIGINT) { _ in print("\nStopped."); exit(0) }
route(pair: pairs[0])
guard AudioOutputUnitStart(unit) == noErr else { print("Could not start the output device."); exit(1) }
let amp = pow(10, level / 20)
for p in pairs {
    route(pair: p)
    tone.freq = baseFreq * pow(1.25, Double(p))
    print("Playing on output channels \(2 * p + 1)-\(2 * p + 2)  (\(Int(tone.freq)) Hz) ...")
    tone.target = amp; Thread.sleep(forTimeInterval: seconds)
    tone.target = 0; Thread.sleep(forTimeInterval: 1)
}
AudioOutputUnitStop(unit)
print("""

Done. Record for each pair: which M32 channel moved, and whether any other channel or any input-signal leaked in.
PASS (Test 1): pair 1-2 reached the leveled pair, pair 3-4 reached the backup pair, nothing else moved.
""")
