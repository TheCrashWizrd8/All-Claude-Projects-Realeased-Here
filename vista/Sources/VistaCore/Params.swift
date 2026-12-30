import Foundation

/// Every scene engine reads the same table of settings. Engines ignore the ones they don't use.
/// The raw value is the slot in the GPU uniform array, so never reorder existing cases: only append.
public enum ParamID: Int, CaseIterable, Codable, Sendable {
    case season = 0        // 0 spring, 1 summer, 2 autumn, 3 winter (wraps: 4 = spring again)
    case timeOfDay         // 0 midnight, 0.25 sunrise, 0.5 noon, 0.75 sunset
    case wind              // base wind strength
    case sway              // extra movement, usually driven by audio
    case glow              // sun / light intensity
    case fog               // haze between layers
    case clouds            // cloud cover
    case precipitation     // rain, or snow in winter
    case particles         // leaves, petals, fireflies, snow, dust
    case rays              // light shafts
    case hue               // colour shift, -0.5…0.5 turns
    case saturation
    case brightness
    case speed             // overall animation speed
    case density           // trees, waves, ridges, shapes
    case drift             // slow camera movement
    case colorA            // abstract palette hue A, 0…1
    case colorB            // abstract palette hue B, 0…1
    case pulse             // beat flash, usually driven by audio
    case aurora            // northern lights (sky, lake, mountains)
    case water             // water level / ripple amount (lake), river (forest)
    case vignette

    public static let count = 24          // slots reserved in the GPU uniform array (room to grow)

    public var key: String {
        switch self {
        case .season: "season"; case .timeOfDay: "timeOfDay"; case .wind: "wind"; case .sway: "sway"
        case .glow: "glow"; case .fog: "fog"; case .clouds: "clouds"; case .precipitation: "precipitation"
        case .particles: "particles"; case .rays: "rays"; case .hue: "hue"; case .saturation: "saturation"
        case .brightness: "brightness"; case .speed: "speed"; case .density: "density"; case .drift: "drift"
        case .colorA: "colorA"; case .colorB: "colorB"; case .pulse: "pulse"; case .aurora: "aurora"
        case .water: "water"; case .vignette: "vignette"
        }
    }

    public var label: String {
        switch self {
        case .season: "Season"; case .timeOfDay: "Time of day"; case .wind: "Wind"; case .sway: "Sway (audio)"
        case .glow: "Light"; case .fog: "Fog"; case .clouds: "Clouds"; case .precipitation: "Rain / snow"
        case .particles: "Particles"; case .rays: "Light rays"; case .hue: "Colour shift"; case .saturation: "Saturation"
        case .brightness: "Brightness"; case .speed: "Speed"; case .density: "Density"; case .drift: "Camera drift"
        case .colorA: "Colour A"; case .colorB: "Colour B"; case .pulse: "Pulse (audio)"; case .aurora: "Aurora"
        case .water: "Water"; case .vignette: "Vignette"
        }
    }

    public init?(key: String) {
        guard let p = ParamID.allCases.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame }) else { return nil }
        self = p
    }

    public var range: ClosedRange<Float> {
        switch self {
        case .season: 0...4
        case .hue: -0.5...0.5
        case .saturation, .brightness: 0...2
        case .speed: 0...3
        default: 0...1
        }
    }

    public var defaultValue: Float {
        switch self {
        case .season: 1; case .timeOfDay: 0.45; case .wind: 0.3; case .sway: 0; case .glow: 0.7
        case .fog: 0.3; case .clouds: 0.3; case .precipitation: 0; case .particles: 0.3; case .rays: 0.3
        case .hue: 0; case .saturation: 1; case .brightness: 1; case .speed: 1; case .density: 0.5
        case .drift: 0.3; case .colorA: 0.6; case .colorB: 0.85; case .pulse: 0; case .aurora: 0
        case .water: 0.5; case .vignette: 0.35
        }
    }

    /// Season and colour hues go round in a circle, so blending takes the short way round.
    public var isCircular: Bool { self == .season || self == .colorA || self == .colorB }
    var period: Float { self == .season ? 4 : 1 }

    public func clamp(_ v: Float) -> Float {
        if isCircular { let p = period; let m = v.truncatingRemainder(dividingBy: p); return m < 0 ? m + p : m }
        return min(max(v, range.lowerBound), range.upperBound)
    }
}

/// A full set of scene settings.
public struct SceneParams: Equatable, Sendable {
    public var values: [Float]

    public init() { values = (0..<ParamID.count).map { i in ParamID(rawValue: i)?.defaultValue ?? 0 } }
    public init(_ overrides: [ParamID: Float]) {
        self.init()
        for (k, v) in overrides { self[k] = v }
    }

    public subscript(_ p: ParamID) -> Float {
        get { values[p.rawValue] }
        set { values[p.rawValue] = p.clamp(newValue) }
    }

    /// Blends towards `other`; t = 0 gives self, t = 1 gives other. Circular settings take the short way round.
    public func lerp(to other: SceneParams, _ t: Float) -> SceneParams {
        var r = self
        let t = min(max(t, 0), 1)
        for p in ParamID.allCases {
            let a = self[p], b = other[p]
            if p.isCircular {
                var d = (b - a).truncatingRemainder(dividingBy: p.period)
                if d > p.period / 2 { d -= p.period } else if d < -p.period / 2 { d += p.period }
                r[p] = a + d * t
            } else {
                r[p] = a + (b - a) * t
            }
        }
        return r
    }

    /// As a dictionary of key → value, for show files and the web panel.
    public var dictionary: [String: Float] {
        Dictionary(uniqueKeysWithValues: ParamID.allCases.map { ($0.key, self[$0]) })
    }
    public init(dictionary: [String: Float]) {
        self.init()
        for (k, v) in dictionary { if let p = ParamID(key: k) { self[p] = v } }
    }
}

extension SceneParams: Codable {
    public init(from decoder: Decoder) throws {
        self.init(dictionary: try decoder.singleValueContainer().decode([String: Float].self))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer(); try c.encode(dictionary)
    }
}

/// Easing for transitions.
public enum Easing: String, Codable, CaseIterable, Sendable {
    case linear, smooth, easeIn, easeOut
    public func apply(_ x: Float) -> Float {
        let t = min(max(x, 0), 1)
        switch self {
        case .linear: return t
        case .smooth: return t * t * (3 - 2 * t)
        case .easeIn: return t * t
        case .easeOut: return 1 - (1 - t) * (1 - t)
        }
    }
}
