import AudioIO
import AudioToolbox
import CoreAudio
import Foundation

// TapProbe: tests Core Audio PROCESS TAPS (macOS 14.2+) as a replacement for BlackHole (Test 3 of the Focusrite spike).
// It captures one app's audio and plays it out of a chosen device, so you can check the whole chain on the M32.
//
//   TapProbe --list                                  apps that are using audio right now
//   TapProbe --demo --output "Scarlett" --offset 0   taps a test tone (afplay) instead of ProPresenter
//   TapProbe --process ProPresenter --output "Scarlett" --offset 0 [--mute]
//
// SAFE BY DEFAULT: without --mute the app keeps playing to its own output, and this only adds a second copy.
// With --mute the app's audio goes ONLY through this tool: that is the real test, and the dangerous one
// (if capture permission is denied, a muting tap can silence the app). TapProbe warns loudly when it sees that.
// Stop with Control-C (the tap and the mute are removed cleanly). To test a crash: kill -9 the TapProbe process
// and note how quickly the app's audio returns to its own output.

setvbuf(stdout, nil, _IOLBF, 0)
let args = Array(CommandLine.arguments.dropFirst())
func opt(_ n: String) -> String? { if let i = args.firstIndex(of: n), i + 1 < args.count { return args[i + 1] }; return nil }
func flag(_ n: String) -> Bool { args.contains(n) }
let sysObj = AudioObjectID(kAudioObjectSystemObject)

if #unavailable(macOS 14.2) { print("Process taps need macOS 14.2 or later. This Mac: \(ProcessInfo.processInfo.operatingSystemVersionString). Result: NOT AVAILABLE."); exit(2) }

func addr(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}
func getU32(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32? {
    var a = addr(s); var v: UInt32 = 0; var sz = UInt32(4)
    return AudioObjectGetPropertyData(o, &a, 0, nil, &sz, &v) == noErr ? v : nil
}
func getString(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> String? {
    var a = addr(s); var cf: Unmanaged<CFString>?; var sz = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(o, &a, 0, nil, &sz, &cf) == noErr, let c = cf else { return nil }
    return c.takeRetainedValue() as String
}
struct AudioProc { let obj: AudioObjectID; let pid: Int32; let bundle: String; let running: Bool }
func audioProcesses() -> [AudioProc] {
    var a = addr(kAudioHardwarePropertyProcessObjectList); var sz: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(sysObj, &a, 0, nil, &sz) == noErr else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(sz) / 4)
    guard AudioObjectGetPropertyData(sysObj, &a, 0, nil, &sz, &ids) == noErr else { return [] }
    return ids.map { AudioProc(obj: $0, pid: Int32(getU32($0, kAudioProcessPropertyPID) ?? 0), bundle: getString($0, kAudioProcessPropertyBundleID) ?? "?", running: (getU32($0, kAudioProcessPropertyIsRunningOutput) ?? 0) != 0) }
}

if flag("--list") || (opt("--process") == nil && !flag("--demo")) {
    print("Apps known to Core Audio (* = playing audio right now):")
    for p in audioProcesses() { print("  \(p.running ? "*" : " ") pid \(p.pid)  \(p.bundle)") }
    print("\nUsage: TapProbe --process <part of bundle id or name> --output \"<device>\" [--offset N] [--mute]   |   TapProbe --demo --output \"<device>\"")
    exit(0)
}

let devices = AudioDevices.all()
guard let outName = opt("--output"), let outDev = devices.first(where: { $0.outputChannels >= 2 && $0.name.localizedCaseInsensitiveContains(outName) }) else {
    print("Choose an output with --output \"<part of device name>\". Output devices:")
    for d in devices where d.outputChannels >= 2 { print("  \(d.name) (\(d.outputChannels) out)") }
    exit(1)
}
let offset = Int(opt("--offset") ?? "0") ?? 0
let mute = flag("--mute")

// ---- the app to tap
var demoChild: Process?
var target: AudioProc?
if flag("--demo") {
    let wav = FileManager.default.temporaryDirectory.appendingPathComponent("tapprobe-tone.wav")
    var d = Data(); let n = 48_000 * 120
    func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
    func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
    d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + n * 4)); d.append("WAVEfmt ".data(using: .ascii)!)
    u32(16); u16(1); u16(2); u32(48_000); u32(192_000); u16(4); u16(16); d.append("data".data(using: .ascii)!); u32(UInt32(n * 4))
    var pcm = [Int16](repeating: 0, count: n * 2)
    for i in 0..<n { let v = Int16(0.1 * sin(2 * .pi * 440 * Double(i) / 48_000) * 32767); pcm[2*i] = v; pcm[2*i+1] = v }
    pcm.withUnsafeBytes { d.append(contentsOf: $0) }; try? d.write(to: wav)
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/afplay"); p.arguments = [wav.path]
    try? p.run(); demoChild = p
    print("Demo: playing a 440 Hz test tone with afplay (pid \(p.processIdentifier)) and tapping it...")
    for _ in 0..<40 { Thread.sleep(forTimeInterval: 0.1); if let t = audioProcesses().first(where: { $0.pid == p.processIdentifier }) { target = t; break } }
} else if let name = opt("--process") {
    target = audioProcesses().first { $0.bundle.localizedCaseInsensitiveContains(name) }
        ?? NSWorkspace_pid(matching: name).flatMap { pid in audioProcesses().first { $0.pid == pid } }
}
func NSWorkspace_pid(matching name: String) -> Int32? {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-i", "-n", name]
    let pipe = Pipe(); p.standardOutput = pipe; try? p.run(); p.waitUntilExit()
    return Int32(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}
guard let proc = target else { print("Could not find that app in Core Audio's process list. It must have played audio at least once. Try --list."); exit(1) }
print("Tapping pid \(proc.pid) (\(proc.bundle)) -> \(outDev.name) channels \(offset + 1)-\(offset + 2). Mute mode: \(mute ? "ON (app's own output is silenced)" : "off (app keeps playing normally)")")

@available(macOS 14.2, *)
func runTap(proc: AudioProc, outDev: AudioDeviceInfo, offset: Int, mute: Bool) -> Never {
    // Report each setup stage, and say so if one never returns. A silent hang here (for example waiting on a
    // permission prompt nobody can answer) must be detectable by the real app too.
    var stage = "starting", stageSince = Date(), setupDone = false
    let stageLock = NSLock()
    func enter(_ s: String) { stageLock.lock(); stage = s; stageSince = Date(); stageLock.unlock(); print("[setup] \(s)") }
    Thread.detachNewThread {
        var warned = false
        while true {
            Thread.sleep(forTimeInterval: 0.5)
            stageLock.lock(); let st = stage, since = Date().timeIntervalSince(stageSince), done = setupDone; stageLock.unlock()
            if done { return }
            if since > 5 && !warned { warned = true
                print("RESULT: STUCK for \(Int(since)) s in '\(st)' and not returning. Probably waiting on an audio-capture permission prompt that nobody can answer. The real app needs a timeout around this step.")
            }
        }
    }
    // ---- create the tap + a private aggregate device holding the tap and the output device
    enter("creating process tap (muteBehavior: \(mute ? "mutedWhenTapped" : "unmuted"))")
    let tapDesc = CATapDescription(stereoMixdownOfProcesses: [proc.obj])
    tapDesc.uuid = UUID(); tapDesc.name = "TapProbe"; tapDesc.isPrivate = true
    tapDesc.muteBehavior = mute ? .mutedWhenTapped : .unmuted
    var tapID = AudioObjectID(kAudioObjectUnknown)
    var st = AudioHardwareCreateProcessTap(tapDesc, &tapID)
    guard st == noErr else { print("RESULT: could not create the tap (error \(st)). On a Mac with audio capture blocked by policy this is expected."); exit(3) }

    enter("creating private aggregate device (tap + \(outDev.name))")
    let aggUID = UUID().uuidString
    let aggDict: [String: Any] = [
        kAudioAggregateDeviceNameKey: "TapProbe", kAudioAggregateDeviceUIDKey: aggUID,
        kAudioAggregateDeviceMainSubDeviceKey: outDev.uid, kAudioAggregateDeviceIsPrivateKey: true,
        kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
        kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outDev.uid]],
        kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tapDesc.uuid.uuidString]],
    ]
    var aggID = AudioObjectID(kAudioObjectUnknown)
    st = AudioHardwareCreateAggregateDevice(aggDict as CFDictionary, &aggID)
    guard st == noErr else { AudioHardwareDestroyProcessTap(tapID); print("RESULT: could not create the aggregate device (error \(st))."); exit(3) }

    final class Meter { var peak: Float = 0; var beats = 0 }
    let meter = Meter()
    enter("creating audio callback")
    var ioProc: AudioDeviceIOProcID?
    let outCh = outDev.outputChannels
    st = AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggID, nil) { _, inData, _, outData, _ in
        meter.beats &+= 1
        let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData))
        let outs = UnsafeMutableAudioBufferListPointer(outData)
        guard let ob = outs.first, let od = ob.mData?.assumingMemoryBound(to: Float.self) else { return }
        let ch = Int(ob.mNumberChannels), frames = Int(ob.mDataByteSize) / (4 * max(ch, 1))
        for i in 0..<(frames * ch) { od[i] = 0 }
        // the tap's stereo mixdown is the LAST input stream(s): one interleaved 2-ch buffer, or two mono buffers
        var l: UnsafeMutablePointer<Float>?, r: UnsafeMutablePointer<Float>?, stride = 1
        if let last = ins.last, last.mNumberChannels == 2 { l = last.mData?.assumingMemoryBound(to: Float.self); r = l.map { $0 + 1 }; stride = 2 }
        else if ins.count >= 2 { l = ins[ins.count - 2].mData?.assumingMemoryBound(to: Float.self); r = ins[ins.count - 1].mData?.assumingMemoryBound(to: Float.self) }
        guard let L = l, let R = r else { return }
        let avail = min(frames, Int(ins.last?.mDataByteSize ?? 0) / (4 * (stride == 2 ? 2 : 1)))
        for i in 0..<avail {
            let a = L[i * stride], b = R[i * stride]
            meter.peak = max(meter.peak, abs(a), abs(b))
            if offset + 1 < ch { od[i * ch + offset] = a; od[i * ch + offset + 1] = b }
        }
    }
    guard st == noErr, let io = ioProc else { print("Could not create the audio callback (error \(st))."); exit(3) }
    enter("starting the device")
    guard AudioDeviceStart(aggID, io) == noErr else { print("Could not start the aggregate device."); exit(3) }
    let started = Date()
    stageLock.lock(); setupDone = true; stageLock.unlock()
    print("[setup] running")
    print("Running. Control-C to stop (this removes the tap and restores the app's own output).\n")

    func cleanup() {
        AudioDeviceStop(aggID, io); AudioDeviceDestroyIOProcID(aggID, io)
        AudioHardwareDestroyAggregateDevice(aggID); AudioHardwareDestroyProcessTap(tapID)
        demoChild?.terminate()
    }
    signal(SIGINT, SIG_IGN)
    let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    sigint.setEventHandler { cleanup(); print("\nStopped cleanly: tap removed, app audio restored."); exit(0) }
    sigint.resume()

    // ---- report once a second; flag the dangerous case (app is playing but the tap delivers silence)
    var silentSeconds = 0
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + 1, repeating: 1)
    timer.setEventHandler {
        let db = meter.peak > 0 ? 20 * log10(Double(meter.peak)) : -120
        let running = (getU32(proc.obj, kAudioProcessPropertyIsRunningOutput) ?? 0) != 0
        var note = ""
        if running && meter.peak == 0 { silentSeconds += 1 } else { silentSeconds = 0 }
        if silentSeconds >= 3 {
            note = mute ? "  <-- DANGER: app is playing but the tap is SILENT and the app is MUTED. Audio permission is probably denied. Press Control-C."
                        : "  <-- app is playing but the tap is silent: audio capture permission is probably denied (System Settings > Privacy & Security)."
        }
        print(String(format: "t=%3.0fs  tap peak %6.1f dBFS  callbacks %d  app playing: %@%@", Date().timeIntervalSince(started), db, meter.beats, running ? "yes" : "no", note))
        meter.peak = 0
        if let c = demoChild, !c.isRunning { print("Demo tone finished."); cleanup(); exit(0) }
    }
    timer.resume()
    dispatchMain()

}

if #available(macOS 14.2, *) { runTap(proc: proc, outDev: outDev, offset: offset, mute: mute) }
