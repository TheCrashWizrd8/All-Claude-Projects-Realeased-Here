import Foundation

/// One layer ready for the GPU: settings with audio applied and its own animation clock.
public struct RenderLayer: Equatable, Sendable {
    public var engine: EngineID
    public var params: SceneParams
    public var opacity: Float
    public var time: Float
    public var seed: Float
    public init(engine: EngineID, params: SceneParams, opacity: Float, time: Float, seed: Float) {
        self.engine = engine; self.params = params; self.opacity = opacity; self.time = time; self.seed = seed
    }
}

/// Everything the renderer needs for one frame.
public struct FramePlan: Equatable, Sendable {
    public var layers: [RenderLayer]
    public var master: Float           // 0 = black (blackout), 1 = normal
    public var audio: [String: AudioFeatures]
    public init(layers: [RenderLayer], master: Float, audio: [String: AudioFeatures]) {
        self.layers = layers; self.master = master; self.audio = audio
    }
}

/// The heart of Vista: the show, what's on screen, and what the operator just did. No Apple frameworks, so it's
/// tested on Linux. The app owns one of these on the main thread and calls `frame` 30 times a second.
public struct VistaState: Sendable {
    public var show: Show
    public private(set) var mixer: Mixer
    public var modulator: Modulator
    public private(set) var blackout = false
    public private(set) var frozen = false
    public private(set) var master: Float = 1
    public private(set) var log: [String] = []          // recent operator actions, newest last
    private var clocks: [Float: Float] = [:]           // layer seed → animation time
    public private(set) var now: Double = 0

    public init(show: Show) {
        self.show = show
        mixer = Mixer(show.startLook)
        modulator = Modulator(routes: show.routes)
        modulator.master = show.reactivity
    }

    public var presets: [Preset] { show.presets }
    public var target: Look { mixer.target }
    public var onAir: Look { mixer.current(at: now) }
    public var transitioning: Bool { mixer.isTransitioning(at: now) }
    public var transitionProgress: Float { mixer.progress(at: now) }

    // MARK: Operator actions

    @discardableResult
    public mutating func perform(_ c: ControlCommand, at time: Double? = nil) -> Bool {
        let t = time ?? now
        var ok = true
        switch c {
        case .go:
            if let cue = show.cueList.go() { fire(cue, at: t) } else { ok = false }
        case .back:
            if let cue = show.cueList.back() { fire(cue, at: t) } else { ok = false }
        case .reset:
            show.cueList.reset()
        case .cue(let n):
            if let cue = show.cueList.jump(to: n - 1) { fire(cue, at: t) } else { ok = false }
        case .preset(let name, let secs):
            if let p = show.findPreset(name) { mixer.take(Look(p), seconds: secs ?? show.defaultTransition, at: t) } else { ok = false }
        case .param(let p, let v, let secs):
            if let s = secs, s > 0 { mixer.change([p: v], seconds: s, at: t) } else { mixer.set(p, v) }
        case .paramNormalized(let p, let v):
            let r = p.range
            mixer.set(p, r.lowerBound + (r.upperBound - r.lowerBound) * min(max(v, 0), 1))
        case .blackout(let b): blackout = b ?? !blackout
        case .freeze(let b): frozen = b ?? !frozen
        case .reactivity(let v): modulator.master = v; show.reactivity = v
        case .transition(let s): show.defaultTransition = s
        }
        note((ok ? "" : "Ignored: ") + c.description)
        return ok
    }

    public mutating func take(_ preset: Preset, seconds: Double? = nil) {
        mixer.take(Look(preset), seconds: seconds ?? show.defaultTransition, at: now)
        note("Preset \(preset.name)")
    }

    /// Live slider move.
    public mutating func set(_ p: ParamID, _ v: Float) { mixer.set(p, v) }

    private mutating func fire(_ cue: Cue, at t: Double) {
        let base = mixer.isTransitioning(at: t) && mixer.kind == .crossfade ? mixer.target : mixer.current(at: t)
        let look = cue.look(from: base, presets: show.presets)
        mixer.take(look, seconds: cue.seconds, easing: cue.easing, at: t)
        note("Cue \(show.cueList.position + 1): \(cue.name)")
    }

    private mutating func note(_ s: String) {
        log.append(s)
        if log.count > 50 { log.removeFirst(log.count - 50) }
    }

    // MARK: Show editing

    public mutating func setRoutes(_ r: [ModRoute]) { modulator.routes = r; show.routes = r }

    /// Saves what's on screen as a new custom preset.
    @discardableResult
    public mutating func saveCurrentAsPreset(name: String) -> Preset {
        let base = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        var id = "custom-" + String(base)
        var n = 2
        while show.presets.contains(where: { $0.id == id }) { id = "custom-\(String(base))-\(n)"; n += 1 }
        let p = Preset(id: id, name: name, engine: mixer.target.engine, params: mixer.target.params)
        show.customPresets.append(p)
        return p
    }

    /// Adds a cue that recreates what's on screen.
    public mutating func addCueFromCurrent(name: String, seconds: Double? = nil) {
        let look = mixer.target
        var cue = Cue(name: name, seconds: seconds ?? show.defaultTransition)
        if let pid = look.presetID { cue.presetID = pid }
        else {
            let p = saveCurrentAsPreset(name: name)
            cue.presetID = p.id
        }
        show.cueList.cues.append(cue)
    }

    // MARK: Frames

    /// Advances to `time` and returns what to draw. `audio` maps source id → features.
    public mutating func frame(at time: Double, audio: [String: AudioFeatures]) -> FramePlan {
        let dt = Float(max(0, min(time - now, 0.5)))
        now = time
        modulator.update(sources: audio, dt: dt)
        let goal: Float = blackout ? 0 : 1
        master += (goal - master) * min(1, dt / 0.6)
        if abs(goal - master) < 0.002 { master = goal }

        let layers = mixer.layers(at: time)
        var live = Set<Float>()
        var out: [RenderLayer] = []
        for l in layers {
            let p = modulator.apply(to: l.params)
            let speed = p[.speed]
            let clock = (clocks[l.seed] ?? 0) + (frozen ? 0 : dt * speed)
            clocks[l.seed] = clock.truncatingRemainder(dividingBy: 36_000)      // wrap every 10 h of animation
            live.insert(l.seed)
            out.append(RenderLayer(engine: l.engine, params: p, opacity: l.opacity, time: clock, seed: l.seed))
        }
        for k in clocks.keys where !live.contains(k) { clocks[k] = nil }      // a finished layer starts fresh next time
        return FramePlan(layers: out, master: master, audio: audio)
    }
}

/// A compact description of the state for the web panel and status displays.
public struct StateSnapshot: Codable, Equatable, Sendable {
    public struct PresetInfo: Codable, Equatable, Sendable { public var id: String; public var name: String; public var engine: String }
    public struct CueInfo: Codable, Equatable, Sendable { public var number: Int; public var name: String; public var summary: String }
    public struct ParamInfo: Codable, Equatable, Sendable {
        public var key: String; public var label: String; public var value: Float; public var min: Float; public var max: Float; public var display: String
    }

    public var show: String
    public var engine: String
    public var preset: String?
    public var presets: [PresetInfo]
    public var cues: [CueInfo]
    public var position: Int
    public var nextCue: String?
    public var params: [ParamInfo]
    public var blackout: Bool
    public var frozen: Bool
    public var reactivity: Float
    public var transition: Double
    public var transitioning: Bool
    public var audio: [String: Float]       // source name → level
    public var log: [String]

    public init(_ s: VistaState, audioLevels: [String: Float] = [:]) {
        show = s.show.name
        let t = s.target
        engine = t.engine.name
        preset = t.presetID.flatMap { id in s.presets.first { $0.id == id }?.name }
        presets = s.presets.map { PresetInfo(id: $0.id, name: $0.name, engine: $0.engine.name) }
        cues = s.show.cueList.cues.enumerated().map { CueInfo(number: $0.offset + 1, name: $0.element.name, summary: $0.element.summary(presets: s.presets)) }
        position = s.show.cueList.position + 1
        nextCue = s.show.cueList.next?.name
        params = t.engine.params.map {
            ParamInfo(key: $0.key, label: $0.label, value: t.params[$0], min: $0.range.lowerBound, max: $0.range.upperBound,
                      display: ParamFormat.value($0, t.params[$0]))
        }
        blackout = s.blackout
        frozen = s.frozen
        reactivity = s.modulator.master
        transition = s.show.defaultTransition
        transitioning = s.transitioning
        audio = audioLevels
        log = Array(s.log.suffix(8))
    }
}
