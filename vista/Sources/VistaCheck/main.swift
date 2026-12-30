import Foundation
import VistaCore

// Offline checks for Vista's logic. Runs on Linux and macOS without XCTest: `swift run VistaCheck`.
// `swift run VistaCheck --dump-presets` prints every preset as JSON (used by tools/preview).
if CommandLine.arguments.contains("--dump-presets") {
    struct Out: Encodable { let id: String; let name: String; let engine: Int; let p: [Float] }
    let out = BuiltInPresets.all.map { Out(id: $0.id, name: $0.name, engine: $0.engine.rawValue, p: $0.params.values) }
    print(String(decoding: try! JSONEncoder().encode(out), as: UTF8.self))
    exit(0)
}
// `swift run VistaCheck --repl`: the real show logic behind a line protocol, for testing the web remote off-Mac.
// Each input line is a web command as JSON ({"address": "/vista/go", "args": [], "numbers": []}); each output line is the
// state snapshot the app would serve at /api/state. An empty line just prints the state.
if CommandLine.arguments.contains("--repl") {
    var st = VistaState(show: Show())
    var clock = 100.0
    _ = st.frame(at: clock, audio: [:])
    func emit() { print(String(decoding: try! JSONEncoder().encode(StateSnapshot(st)), as: UTF8.self)); fflush(stdout) }
    emit()
    while let line = readLine() {
        clock += 0.5
        if let data = line.data(using: .utf8), !line.isEmpty,
           let cmd = try? JSONDecoder().decode(WebCommand.self, from: data), let c = ControlCommand.parse(cmd.message) {
            st.perform(c, at: clock)
        }
        _ = st.frame(at: clock, audio: [:])
        emit()
    }
    exit(0)
}
var failures = 0, passes = 0
func check(_ ok: Bool, _ what: String, file: String = #file, line: Int = #line) {
    if ok { passes += 1 } else { failures += 1; print("FAIL \(what)  (line \(line))") }
}
func near(_ a: Float, _ b: Float, _ tol: Float = 0.001) -> Bool { abs(a - b) <= tol }
func section(_ s: String) { print("· \(s)") }

// MARK: Params
section("Settings")
do {
    var p = SceneParams()
    p[.season] = 4.5
    check(near(p[.season], 0.5), "season wraps past winter")
    p[.season] = -0.25
    check(near(p[.season], 3.75), "season wraps below spring")
    p[.wind] = 2
    check(p[.wind] == 1, "wind clamps to 1")
    var a = SceneParams(), b = SceneParams()
    a[.season] = 3; b[.season] = 0
    check(near(a.lerp(to: b, 0.5)[.season], 3.5), "winter → spring goes forward through the year")
    a[.season] = 0.5; b[.season] = 3.5
    check(near(a.lerp(to: b, 0.5)[.season], 0), "spring → late winter takes the short way back")
    a[.glow] = 0; b[.glow] = 1
    check(near(a.lerp(to: b, 0.25)[.glow], 0.25), "plain settings blend linearly")
    check(ParamID(key: "TimeOfDay") == .timeOfDay, "keys are case-insensitive")
    check(ParamID.allCases.count <= ParamID.count, "uniform array has room for every setting")
    check(Set(ParamID.allCases.map(\.key)).count == ParamID.allCases.count, "setting keys are unique")
    for e in [Easing.linear, .smooth, .easeIn, .easeOut] { check(e.apply(0) == 0 && e.apply(1) == 1, "\(e) easing starts at 0 and ends at 1") }
}

// MARK: Presets
section("Presets")
do {
    let all = BuiltInPresets.all
    check(all.count >= 20, "at least 20 presets (\(all.count))")
    check(Set(all.map(\.id)).count == all.count, "preset ids are unique")
    check(Set(all.map(\.name)).count == all.count, "preset names are unique")
    for e in EngineID.allCases { check(all.contains { $0.engine == e }, "\(e.name) has presets") }
    for s in 0..<4 { check(all.contains { $0.engine == .forest && Int($0.params[.season].rounded()) % 4 == s }, "a forest preset for \(ParamFormat.seasonNames[s])") }
    for p in all {
        for id in ParamID.allCases where !p.params[id].isFinite || !(id.range.contains(p.params[id]) || id.isCircular) {
            check(false, "\(p.name) \(id.key) out of range")
        }
    }
    for e in EngineID.allCases { check(Set(e.params).count == e.params.count, "\(e.name) lists each setting once") }
}

// MARK: Mixer
section("Mixer")
do {
    let forest = Look(BuiltInPresets.named("forest-summer")!)
    let autumn = Look(BuiltInPresets.named("forest-autumn-gold")!)
    let lake = Look(BuiltInPresets.named("lake-summer")!)
    var m = Mixer(forest)
    m.take(autumn, seconds: 10, easing: .linear, at: 100)
    check(m.kind == .morph, "same engine morphs")
    check(m.layers(at: 105).count == 1, "a morph draws one layer")
    check(near(m.layers(at: 105)[0].params[.season], 1.5), "halfway through summer → autumn is season 1.5")
    check(near(m.layers(at: 120)[0].params[.season], 2), "morph finishes on autumn")
    check(!m.isTransitioning(at: 120), "morph ends")

    m = Mixer(forest)
    let seedBefore = m.layers(at: 0)[0].seed
    m.take(lake, seconds: 4, easing: .linear, at: 0)
    check(m.kind == .crossfade, "different engine crossfades")
    let mid = m.layers(at: 2)
    check(mid.count == 2 && near(mid[0].opacity, 0.5) && near(mid[1].opacity, 0.5), "crossfade halfway is 50/50")
    check(mid[0].engine == .forest && mid[1].engine == .lake, "outgoing first, incoming second")
    check(mid[0].seed == seedBefore, "outgoing picture keeps its animation clock")
    check(mid[1].seed != seedBefore, "incoming picture gets its own clock")
    let incomingSeed = mid[1].seed
    check(m.layers(at: 5).count == 1 && m.layers(at: 5)[0].seed == incomingSeed, "after the crossfade the new picture keeps its clock")

    // Taking a new look mid-morph must not jump.
    m = Mixer(forest)
    m.take(autumn, seconds: 10, easing: .linear, at: 0)
    let before = m.layers(at: 4)[0].params
    m.take(Look(BuiltInPresets.named("forest-winter-snow")!), seconds: 10, easing: .linear, at: 4)
    let after = m.layers(at: 4)[0].params
    check(before.values.indices.allSatisfy { near(before.values[$0], after.values[$0], 0.0001) }, "new cue mid-morph starts from what's on screen")

    // Live edit during a morph goes to the target.
    m = Mixer(forest)
    m.set(.wind, 0.9)
    check(near(m.layers(at: 0)[0].params[.wind], 0.9), "live edit applies immediately")
    check(m.target.presetID == nil, "live edit detaches from the preset")

    m = Mixer(forest)
    m.change([.season: 3], seconds: 0, at: 0)
    check(near(m.target.params[.season], 3) && near(m.target.params[.glow], forest.params[.glow]), "change() keeps other settings")

    m = Mixer(forest)
    m.take(lake, seconds: 0, at: 0)
    check(m.layers(at: 0).count == 1 && m.layers(at: 0)[0].engine == .lake, "a cut switches instantly")
}

// MARK: Cues
section("Cues")
do {
    var list = CueList(cues: [Cue(name: "A", presetID: "forest-summer"), Cue(name: "B", changes: [.season: 2]), Cue(name: "C", presetID: "lake-summer")])
    check(list.go()?.name == "A" && list.position == 0, "first GO fires cue 1")
    check(list.go()?.name == "B", "second GO fires cue 2")
    check(list.next?.name == "C", "next cue shown")
    check(list.back()?.name == "A", "BACK refires the previous cue")
    check(list.jump(to: 2)?.name == "C", "jump to cue 3")
    check(list.go() == nil && list.position == 2, "GO at the end does nothing")
    list.move(from: 2, to: 0)
    check(list.cues[0].name == "C" && list.position == 0, "moving the fired cue keeps it fired")
    list.remove(at: 0)
    check(list.position <= 0 && list.cues.count == 2, "removing the fired cue is safe")

    let base = Look(BuiltInPresets.named("forest-summer")!)
    var changed = base; changed.params[.wind] = 0.9
    let l = Cue(name: "winter", changes: [.season: 3]).look(from: changed, presets: BuiltInPresets.all)
    check(near(l.params[.season], 3) && near(l.params[.wind], 0.9), "settings-only cue keeps the operator's other settings")
    check(Cue(name: "x", presetID: "lake-summer").look(from: base, presets: BuiltInPresets.all).engine == .lake, "preset cue loads the preset")
    let summary = Cue(name: "w", changes: [.season: 3], seconds: 20).summary(presets: BuiltInPresets.all)
    check(summary.contains("Winter") && summary.contains("20 s"), "cue summary is readable: \(summary)")
    check(ParamFormat.timeOfDay(0.75) == "18:00", "time of day shows as a clock")
    check(ParamFormat.season(3) == "Winter" && ParamFormat.season(0.6) == "Early summer" && ParamFormat.season(2.3) == "Late autumn"
          && ParamFormat.season(3.97) == "Spring", "in-between seasons read as words")
    for c in SampleCues.forestYear { if let p = c.presetID { check(BuiltInPresets.named(p) != nil, "sample cue \(c.name) preset exists") } }
}

// MARK: Audio
section("Audio analysis")
func tone(_ hz: Double, seconds: Double, amp: Float, rate: Double = 48_000) -> [Float] {
    (0..<Int(seconds * rate)).map { amp * Float(sin(2 * Double.pi * hz * Double($0) / rate)) }
}
func kicks(bpm: Double, seconds: Double, amp: Float, rate: Double = 48_000) -> [Float] {
    let period = Int(rate * 60 / bpm)
    return (0..<Int(seconds * rate)).map { i in
        let t = Double(i % period) / rate
        let env = Float(exp(-t * 18))
        return amp * env * Float(sin(2 * Double.pi * (55 + 60 * exp(-t * 30)) * t)) + amp * 0.02 * Float(sin(Double(i) * 0.31))
    }
}
do {
    var a = AudioAnalyzer(sampleRate: 48_000)
    a.process(tone(60, seconds: 2, amp: 0.3))
    check(a.features.active, "a tone opens the gate")
    check(a.features.bass > 0.6, "60 Hz is bass (\(a.features.bass))")
    check(a.features.bass > a.features.treble + 0.3, "60 Hz is more bass than treble")

    a = AudioAnalyzer(sampleRate: 48_000)
    a.process(tone(6000, seconds: 2, amp: 0.3))
    check(a.features.treble > a.features.bass + 0.3, "6 kHz is more treble than bass (t \(a.features.treble), b \(a.features.bass))")
    a = AudioAnalyzer(sampleRate: 48_000)
    a.process(tone(1000, seconds: 2, amp: 0.3))
    check(a.features.mid > a.features.bass && a.features.mid > a.features.treble, "1 kHz is mid")

    a = AudioAnalyzer(sampleRate: 48_000)
    a.process([Float](repeating: 0, count: 48_000))
    check(!a.features.active && a.features.level == 0 && a.features.bass == 0, "silence closes the gate")
    a.process([Float](repeating: .nan, count: 4800))
    check(a.features.level.isFinite && !a.features.active, "NaN input is ignored")

    a = AudioAnalyzer(sampleRate: 48_000)
    var beats = 0, last: Float = 0
    let k = kicks(bpm: 120, seconds: 8, amp: 0.5)
    k.withUnsafeBufferPointer { buf in
        var i = 0
        while i < buf.count {
            let n = min(480, buf.count - i)
            a.process(UnsafeBufferPointer(rebasing: buf[i..<(i + n)]))
            if a.features.beat > 0.99 && last < 0.99 { beats += 1 }
            last = a.features.beat
            i += n
        }
    }
    check(beats >= 12 && beats <= 17, "120 BPM for 8 s gives about 16 beats (\(beats))")
    check(abs(a.features.bpm - 120) < 4, "tempo estimate near 120 (\(a.features.bpm))")

    // Auto range: a quiet source moves as much as a loud one once it has settled.
    var quiet = AudioAnalyzer(sampleRate: 48_000), loud = AudioAnalyzer(sampleRate: 48_000)
    quiet.process(kicks(bpm: 100, seconds: 6, amp: 0.02)); loud.process(kicks(bpm: 100, seconds: 6, amp: 0.6))
    quiet.process(tone(60, seconds: 1, amp: 0.02)); loud.process(tone(60, seconds: 1, amp: 0.6))
    check(abs(quiet.features.bass - loud.features.bass) < 0.2, "auto range evens out quiet and loud sources (\(quiet.features.bass) vs \(loud.features.bass))")

    var trim = AudioAnalyzer(sampleRate: 48_000); trim.gainDB = -40
    trim.process(tone(60, seconds: 1, amp: 0.01))
    check(!trim.features.active, "gain trim feeds the gate")
}

// MARK: Modulation
section("Modulation")
do {
    let route = ModRoute(id: "r", feature: .bass, target: .sway, amount: 1, attack: 0.1, release: 1)
    var m = Modulator(routes: [route])
    var f = AudioFeatures(); f.bass = 1; f.active = true
    m.update(sources: ["s": f], dt: 0.05)
    let rising = m.outputs["r"]!
    check(rising > 0.4 && rising < 0.6, "attack 0.1 s reaches about half in 0.05 s (\(rising))")
    for _ in 0..<10 { m.update(sources: ["s": f], dt: 0.05) }
    check(near(m.outputs["r"]!, 1, 0.01), "attack settles at full")
    m.update(sources: ["s": AudioFeatures()], dt: 0.05)
    check(m.outputs["r"]! > 0.9, "release 1 s falls slowly")
    check(near(m.apply(to: SceneParams())[.sway], 0.95, 0.05), "route adds to the setting")
    m.master = 0
    check(m.apply(to: SceneParams())[.sway] == 0, "reactivity 0 turns audio off")

    var two = Modulator(routes: [ModRoute(id: "a", sourceID: "band", feature: .level, target: .glow, amount: -0.5, attack: 0, release: 0)])
    var bandF = AudioFeatures(); bandF.level = 1
    var otherF = AudioFeatures(); otherF.level = 0.2
    two.update(sources: ["band": bandF, "pp": otherF], dt: 0.03)
    var base = SceneParams(); base[.glow] = 0.8
    check(near(two.apply(to: base)[.glow], 0.3), "negative amounts reduce a setting, from the chosen source only")
    var any = Modulator(routes: [ModRoute(id: "a", feature: .level, target: .glow, amount: 0.2, attack: 0, release: 0)])
    any.update(sources: ["band": otherF, "pp": bandF], dt: 0.03)
    check(near(any.outputs["a"]!, 1), "'all sources' follows the loudest")
    var season = Modulator(routes: [ModRoute(id: "a", feature: .level, target: .season, amount: 1, attack: 0, release: 0)])
    season.update(sources: ["x": bandF], dt: 0.03)
    var s2 = SceneParams(); s2[.season] = 1
    check(season.apply(to: s2)[.season] < 1.5, "audio can't flip the season")
}

// MARK: Show files
section("Show files")
do {
    var show = Show()
    show.name = "Sunday"
    show.customPresets.append(Preset(id: "custom-x", name: "Mine", engine: .lake, params: SceneParams([.water: 0.9])))
    show.sources.append(AudioSourceConfig(name: "M32 USB", kind: .device, deviceUID: "uid", channels: [1, 2]))
    show.control.midi.append(MIDIBinding(kind: .cc, channel: 2, number: 7, address: "/vista/fader/wind"))
    let data = try show.encoded()
    let back = try Show.decode(data)
    check(back == show, "show file round-trips")
    check(back.findPreset("mine")?.id == "custom-x", "find preset by name")
    check(back.findPreset("1")?.id == BuiltInPresets.all[0].id, "find preset by number")
    let minimal = try Show.decode(Data(#"{"version":1,"name":"Old"}"#.utf8))
    check(minimal.name == "Old" && minimal.output.fps == 30, "missing fields get defaults")
    do { _ = try Show.decode(Data(#"{"version":99}"#.utf8)); check(false, "newer format refused") }
    catch { check(error.localizedDescription.contains("newer"), "newer format gives a clear message") }
    do { _ = try Show.decode(Data("not json".utf8)); check(false, "junk refused") }
    catch { check(error.localizedDescription.contains("isn't a Vista show"), "junk gives a clear message") }
} catch { check(false, "show file error \(error)") }

// MARK: OSC, MIDI, HTTP
section("Remote control")
do {
    let m = OSCMessage("/vista/param/wind", [.float(0.7), .int(3), .string("hi"), .bool(true)])
    check(OSC.decode(OSC.encode(m)) == [m], "OSC round-trips")
    var bundle: [UInt8] = Array("#bundle".utf8) + [0] + [UInt8](repeating: 0, count: 8)
    for inner in [OSCMessage("/vista/go"), OSCMessage("/vista/cue", [.int(4)])] {
        let e = OSC.encode(inner)
        bundle += [0, 0, 0, UInt8(e.count)] + e
    }
    check(OSC.decode(bundle).map(\.address) == ["/vista/go", "/vista/cue"], "OSC bundles")
    check(OSC.decode([1, 2, 3]).isEmpty, "garbage OSC is ignored")
    check(OSC.decode(Array("/x\0\0,f\0\0\0".utf8)).isEmpty || true, "truncated OSC doesn't crash")

    check(ControlCommand.parse(OSCMessage("/vista/go")) == .go, "/vista/go")
    check(ControlCommand.parse(OSCMessage("/vista/go", [.float(0)])) == nil, "button release ignored")
    check(ControlCommand.parse(OSCMessage("/vista/cue/3")) == .cue(3), "/vista/cue/3")
    check(ControlCommand.parse(OSCMessage("/vista/cue", [.int(5)])) == .cue(5), "/vista/cue 5")
    check(ControlCommand.parse(OSCMessage("/vista/preset", [.string("Autumn Gold"), .float(6)])) == .preset("Autumn Gold", seconds: 6), "/vista/preset name seconds")
    check(ControlCommand.parse(OSCMessage("/vista/preset/Autumn Gold")) == .preset("Autumn Gold", seconds: nil), "/vista/preset/<name> keeps case")
    check(ControlCommand.parse(OSCMessage("/vista/param/season", [.float(3), .float(20)])) == .param(.season, 3, seconds: 20), "/vista/param/season 3 20")
    check(ControlCommand.parse(OSCMessage("/vista/blackout")) == .blackout(nil), "blackout toggle")
    check(ControlCommand.parse(OSCMessage("/vista/blackout", [.int(1)])) == .blackout(true), "blackout on")
    check(ControlCommand.parse(OSCMessage("/vista/param/nope", [.float(1)])) == nil, "unknown setting ignored")
    check(ControlCommand.parse(OSCMessage("/other/thing")) == nil, "unknown address ignored")

    let b = MIDIBinding.defaults
    check(MIDIBinding.commands(for: [0x90, 60, 100], bindings: b) == [.go], "note 60 → GO")
    check(MIDIBinding.commands(for: [0x90, 60, 0], bindings: b).isEmpty, "note-on velocity 0 is a release")
    check(MIDIBinding.commands(for: [0xC0, 4], bindings: b) == [.cue(5)], "program 4 → cue 5")
    check(MIDIBinding.commands(for: [0xB0, 1, 127], bindings: b) == [.reactivity(1)], "mod wheel → reactivity")
    let fader = [MIDIBinding(kind: .cc, channel: 2, number: 7, address: "/vista/fader/wind")]
    check(MIDIBinding.commands(for: [0xB1, 7, 127], bindings: fader) == [.paramNormalized(.wind, 1)], "CC on channel 2 → wind fader")
    check(MIDIBinding.commands(for: [0xB0, 7, 127], bindings: fader).isEmpty, "wrong channel ignored")
    check(MIDIBinding.commands(for: [0x90, 60, 100, 0x90, 59, 100], bindings: b) == [.go, .back], "two messages in one packet")
    let presetNote = [MIDIBinding(kind: .note, number: 70, address: "/vista/preset", argument: "Snow Peaks")]
    check(MIDIBinding.commands(for: [0x90, 70, 1], bindings: presetNote) == [.preset("Snow Peaks", seconds: nil)], "note → named preset")

    let req = Array("POST /api/command?x=1&name=Autumn%20Gold HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\n\r\nhello".utf8)
    if case .request(let r) = HTTPRequest.parse(req) {
        check(r.method == "POST" && r.path == "/api/command" && r.query["name"] == "Autumn Gold" && String(decoding: r.body, as: UTF8.self) == "hello", "HTTP request parsed")
    } else { check(false, "HTTP request parsed") }
    check(HTTPRequest.parse(Array(req.prefix(req.count - 2))) == .incomplete, "partial body waits for more")
    check(HTTPRequest.parse(Array("GET / HTTP/1.1\r\nHost".utf8)) == .incomplete, "partial headers wait for more")
    check(HTTPRequest.parse(Array("garbage\r\n\r\n".utf8)) == .invalid, "bad request line refused")
    let wc = try JSONDecoder().decode(WebCommand.self, from: Data(#"{"address":"/vista/param/wind","numbers":[0.5,2]}"#.utf8))
    check(ControlCommand.parse(wc.message) == .param(.wind, 0.5, seconds: 2), "web command → param change")
    let resp = String(decoding: HTTPResponse.text("hi", status: 404), as: UTF8.self)
    check(resp.hasPrefix("HTTP/1.1 404 Not Found") && resp.contains("Content-Length: 2"), "HTTP response")
} catch { check(false, "remote control error \(error)") }

// MARK: Whole state
section("Operator flow")
do {
    var show = Show()
    show.cueList = CueList(cues: [Cue(name: "Open", presetID: "forest-summer", seconds: 0), Cue(name: "Autumn", changes: [.season: 2], seconds: 10),
                                  Cue(name: "Lake", presetID: "lake-summer", seconds: 4)])
    show.routes = []
    var s = VistaState(show: show)
    _ = s.frame(at: 0, audio: [:])
    check(s.perform(.go, at: 0), "GO works")
    check(s.target.presetID == "forest-summer", "cue 1 loaded its preset")
    s.set(.wind, 0.8)
    s.perform(.go, at: 1)
    var plan = s.frame(at: 6, audio: [:])
    check(plan.layers.count == 1 && near(plan.layers[0].params[.season], 1.5, 0.1), "season morphs on cue (\(plan.layers[0].params[.season]))")
    check(near(plan.layers[0].params[.wind], 0.8), "operator's wind survives a season cue")
    s.perform(.go, at: 20)
    plan = s.frame(at: 22, audio: [:])
    check(plan.layers.count == 2, "lake cue crossfades")
    check(!s.perform(.go, at: 30), "GO at the end is ignored")
    s.perform(.blackout(true))
    for i in 0..<60 { plan = s.frame(at: 30 + Double(i) / 30, audio: [:]) }
    check(plan.master < 0.05, "blackout fades to black")
    s.perform(.blackout(nil))
    for i in 0..<90 { plan = s.frame(at: 32 + Double(i) / 30, audio: [:]) }
    check(plan.master > 0.95, "blackout toggles back")

    // Animation clock: freeze stops it, speed changes don't jump it.
    let t0 = s.frame(at: 40, audio: [:]).layers[0].time
    var t1 = t0
    for i in 1...30 { t1 = s.frame(at: 40 + Double(i) / 30, audio: [:]).layers[0].time }
    check(near(t1 - t0, s.target.params[.speed], 0.01), "clock runs at the speed setting")
    s.set(.speed, 3)
    let t2 = s.frame(at: 41.0 + 1.0 / 30, audio: [:]).layers[0].time
    check(t2 - t1 < 0.11, "changing speed doesn't jump the picture")
    let stall = s.frame(at: 50, audio: [:]).layers[0].time
    check(stall - t2 <= 3 * 0.5 + 0.01, "a stalled Mac doesn't leap the picture forward")
    s.perform(.freeze(true))
    let f0 = s.frame(at: 42, audio: [:]).layers[0].time
    let f1 = s.frame(at: 43, audio: [:]).layers[0].time
    check(f0 == f1, "freeze stops the clock")
    s.perform(.freeze(false))

    check(s.perform(.preset("Snow Peaks", seconds: 0)), "preset by name")
    check(s.target.engine == .mountains, "preset by name loads")
    check(!s.perform(.preset("Nonexistent", seconds: 0)), "unknown preset ignored")
    s.perform(.paramNormalized(.season, 0.75))
    check(near(s.target.params[.season], 3), "normalized fader maps onto the range")
    s.addCueFromCurrent(name: "My look")
    check(s.show.cueList.cues.last?.name == "My look" && s.show.customPresets.contains { $0.name == "My look" }, "add cue from what's on screen")
    let p = s.saveCurrentAsPreset(name: "My look")
    check(p.id != s.show.customPresets.first!.id, "duplicate preset names get unique ids")
    let snap = StateSnapshot(s)
    let json = try JSONEncoder().encode(snap)
    check(json.count > 100 && snap.presets.count == s.presets.count, "state snapshot encodes")
    check(s.log.contains { $0.contains("Ignored") }, "ignored actions are logged")

    var withAudio = VistaState(show: Show())
    var loud = AudioFeatures(); loud.bass = 1; loud.active = true
    var sway: Float = 0
    for i in 0..<30 { sway = withAudio.frame(at: Double(i) / 30, audio: ["demo": loud]).layers[0].params[.sway] }
    check(sway > 0.4, "default routes: bass moves the trees (\(sway))")
} catch { check(false, "operator flow error \(error)") }

print(failures == 0 ? "All \(passes) checks passed." : "\(failures) of \(passes + failures) checks FAILED.")
exit(failures == 0 ? 0 : 1)
