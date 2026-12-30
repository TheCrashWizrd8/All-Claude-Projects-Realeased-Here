import Foundation

/// What's on screen: one engine with its settings.
public struct Look: Equatable, Codable, Sendable {
    public var engine: EngineID
    public var params: SceneParams
    public var presetID: String?
    public init(engine: EngineID, params: SceneParams, presetID: String? = nil) {
        self.engine = engine; self.params = params; self.presetID = presetID
    }
    public init(_ preset: Preset) { self.init(engine: preset.engine, params: preset.params, presetID: preset.id) }
}

/// One thing for the renderer to draw. Two layers are drawn only while crossfading between engines.
public struct Layer: Equatable, Sendable {
    public var engine: EngineID
    public var params: SceneParams
    public var opacity: Float
    public var seed: Float            // keeps each layer's animation clock separate
}

/// Moves between looks: settings morph when the engine stays the same, pictures crossfade when it changes.
/// All times are seconds on one clock the caller supplies, so it can be tested without waiting.
public struct Mixer: Sendable {
    public enum Kind: Equatable, Sendable { case none, morph, crossfade }

    /// Where the mixer is heading (or is), which is what live edits change.
    public private(set) var target: Look
    private var from: Look
    private var start: Double = 0
    public private(set) var duration: Double = 0
    public private(set) var easing: Easing = .smooth
    public private(set) var kind: Kind = .none
    private var fromSeed: Float = 0
    private var targetSeed: Float = 17

    public init(_ look: Look) { target = look; from = look }

    public func progress(at now: Double) -> Float {
        guard kind != .none, duration > 0 else { return 1 }
        return Float(min(max((now - start) / duration, 0), 1))
    }
    public func isTransitioning(at now: Double) -> Bool { kind != .none && progress(at: now) < 1 }

    /// The settings as they look right now (mid-morph if a morph is running). For crossfades: the incoming look.
    public func current(at now: Double) -> Look {
        guard kind == .morph, isTransitioning(at: now) else { return target }
        var l = target
        l.params = from.params.lerp(to: target.params, easing.apply(progress(at: now)))
        return l
    }

    /// Starts moving to `look` over `seconds`. Taking a new look mid-transition starts from what's on screen now,
    /// so nothing ever jumps.
    public mutating func take(_ look: Look, seconds: Double, easing: Easing = .smooth, at now: Double) {
        let screen = layers(at: now)
        self.easing = easing
        duration = max(0, seconds)
        start = now
        if duration == 0 {
            if look.engine != layers(at: now).last?.engine { targetSeed = targetSeed == 17 ? 53 : 17 }
            target = look; from = look; kind = .none; return
        }
        if screen.count == 2 {
            // Mid-crossfade: carry on from whichever picture dominates; it's a fresh crossfade from there.
            let dominant = screen[0].opacity >= screen[1].opacity ? screen[0] : screen[1]
            from = Look(engine: dominant.engine, params: dominant.params); fromSeed = dominant.seed
        } else {
            from = Look(engine: screen[0].engine, params: screen[0].params, presetID: target.presetID); fromSeed = screen[0].seed
        }
        kind = from.engine == look.engine ? .morph : .crossfade
        // The outgoing picture keeps its clock; the incoming one gets a different one (morphs keep the same).
        targetSeed = kind == .morph ? fromSeed : (fromSeed == 17 ? 53 : 17)
        target = look
    }

    /// Live edit of one setting: applies straight away to where the mixer is heading.
    public mutating func set(_ p: ParamID, _ v: Float) {
        target.params[p] = v
        target.presetID = nil
    }

    /// Changes only some settings, as a morph over `seconds`, keeping everything else.
    public mutating func change(_ changes: [ParamID: Float], seconds: Double, easing: Easing = .smooth, at now: Double) {
        var l = current(at: now)
        if kind == .crossfade && isTransitioning(at: now) { l = target }
        for (k, v) in changes { l.params[k] = v }
        l.presetID = nil
        take(l, seconds: seconds, easing: easing, at: now)
    }

    public func layers(at now: Double) -> [Layer] {
        let t = easing.apply(progress(at: now))
        switch kind {
        case .crossfade where t < 1:
            return [Layer(engine: from.engine, params: from.params, opacity: 1 - t, seed: fromSeed),
                    Layer(engine: target.engine, params: target.params, opacity: t, seed: targetSeed)]
        case .morph where t < 1:
            return [Layer(engine: target.engine, params: from.params.lerp(to: target.params, t), opacity: 1, seed: targetSeed)]
        default:
            return [Layer(engine: target.engine, params: target.params, opacity: 1, seed: targetSeed)]
        }
    }
}
