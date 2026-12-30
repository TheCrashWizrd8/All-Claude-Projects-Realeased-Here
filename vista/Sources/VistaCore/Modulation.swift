import Foundation

/// One row of the modulation matrix: a sound feature from a source moves a scene setting.
public struct ModRoute: Codable, Identifiable, Equatable, Sendable {
    public static let allSources = "*"           // the loudest of every source

    public var id: String
    public var enabled: Bool
    public var sourceID: String                  // an AudioSourceConfig id, or "*"
    public var feature: AudioFeature
    public var target: ParamID
    public var amount: Float                     // -1…1 of the setting's full range
    public var attack: Float                     // seconds to rise
    public var release: Float                    // seconds to fall
    public var curve: Float                      // 1 = linear, >1 = only strong sounds, <1 = more sensitive

    public init(id: String = UUID().uuidString, enabled: Bool = true, sourceID: String = ModRoute.allSources,
                feature: AudioFeature, target: ParamID, amount: Float, attack: Float = 0.05, release: Float = 0.4, curve: Float = 1) {
        self.id = id; self.enabled = enabled; self.sourceID = sourceID; self.feature = feature; self.target = target
        self.amount = amount; self.attack = attack; self.release = release; self.curve = curve
    }

    public static let defaults: [ModRoute] = [
        ModRoute(feature: .bass, target: .sway, amount: 0.6, attack: 0.08, release: 0.6),
        ModRoute(feature: .beat, target: .pulse, amount: 0.5, attack: 0.01, release: 0.25),
        ModRoute(feature: .level, target: .glow, amount: 0.15, attack: 0.3, release: 1.5),
        ModRoute(feature: .treble, target: .particles, amount: 0.2, attack: 0.1, release: 1.0),
        ModRoute(feature: .mid, target: .wind, amount: 0.15, attack: 0.3, release: 1.2),
    ]
}

/// Runs the matrix every frame. Keeps each route's smoothing between frames.
public struct Modulator: Sendable {
    public var routes: [ModRoute]
    public var master: Float = 1                 // overall audio reactivity, 0…1
    public private(set) var outputs: [String: Float] = [:]   // route id → current 0…1 value, for meters

    public init(routes: [ModRoute] = ModRoute.defaults) { self.routes = routes }

    public static func feature(_ f: AudioFeature, source: String, in sources: [String: AudioFeatures]) -> Float {
        if source == ModRoute.allSources { return sources.values.map { $0.value(f) }.max() ?? 0 }
        return sources[source]?.value(f) ?? 0
    }

    /// Advances smoothing by `dt` seconds. Call once per frame, then `apply` to each layer.
    public mutating func update(sources: [String: AudioFeatures], dt: Float) {
        var next: [String: Float] = [:]
        for r in routes {
            let raw = r.enabled ? Self.feature(r.feature, source: r.sourceID, in: sources) : 0
            let x = powf(min(max(raw, 0), 1), max(r.curve, 0.05))
            let prev = outputs[r.id] ?? 0
            let tau = x > prev ? r.attack : r.release
            let k = tau <= 0.0001 ? 1 : min(1, dt / tau)
            next[r.id] = prev + (x - prev) * k
        }
        outputs = next
    }

    /// The scene settings with audio added on top.
    public func apply(to base: SceneParams) -> SceneParams {
        guard master > 0 else { return base }
        var p = base
        for r in routes where r.enabled {
            let v = outputs[r.id] ?? 0
            let span = r.target.range.upperBound - r.target.range.lowerBound
            // Circular settings (season, hues) only make sense nudged a little: scale down so audio can't flip seasons.
            let scale: Float = r.target.isCircular ? 0.1 : 1
            p[r.target] = p[r.target] + r.amount * v * span * master * scale
        }
        return p
    }
}
