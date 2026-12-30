import Foundation

/// A scene engine: one GPU program that draws a family of looks. The raw value is passed to the shader.
public enum EngineID: Int, CaseIterable, Codable, Sendable {
    case forest = 0, lake, mountains, sky, abstract

    public var name: String {
        switch self {
        case .forest: "Forest"; case .lake: "Lake"; case .mountains: "Mountains"; case .sky: "Sky"; case .abstract: "Abstract light"
        }
    }

    /// The settings this engine actually uses, in the order the operator sees them.
    public var params: [ParamID] {
        let look: [ParamID] = [.hue, .saturation, .brightness, .vignette, .speed, .drift]
        switch self {
        case .forest: return [.season, .timeOfDay, .wind, .sway, .glow, .rays, .fog, .clouds, .precipitation, .particles, .density, .water, .pulse] + look
        case .lake: return [.season, .timeOfDay, .wind, .sway, .glow, .rays, .fog, .clouds, .precipitation, .particles, .water, .aurora, .density, .pulse] + look
        case .mountains: return [.season, .timeOfDay, .wind, .glow, .rays, .fog, .clouds, .precipitation, .aurora, .density, .pulse] + look
        case .sky: return [.timeOfDay, .wind, .glow, .rays, .clouds, .aurora, .particles, .density, .pulse] + look
        case .abstract: return [.colorA, .colorB, .glow, .particles, .density, .sway, .pulse, .rays, .fog] + look
        }
    }
}

public struct Preset: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var engine: EngineID
    public var params: SceneParams
    public var builtIn: Bool

    public init(id: String, name: String, engine: EngineID, params: SceneParams, builtIn: Bool = false) {
        self.id = id; self.name = name; self.engine = engine; self.params = params; self.builtIn = builtIn
    }
}

public enum BuiltInPresets {
    private static func p(_ id: String, _ name: String, _ e: EngineID, _ v: [ParamID: Float]) -> Preset {
        Preset(id: id, name: name, engine: e, params: SceneParams(v), builtIn: true)
    }

    public static let all: [Preset] = [
        // Forest
        p("forest-spring-morning", "Spring Morning", .forest, [.water: 0, .season: 0, .timeOfDay: 0.33, .wind: 0.3, .glow: 0.75, .rays: 0.55, .fog: 0.35, .particles: 0.35, .clouds: 0.2]),
        p("forest-summer", "Summer Forest", .forest, [.water: 0, .season: 1, .timeOfDay: 0.48, .wind: 0.35, .glow: 0.85, .rays: 0.35, .fog: 0.15, .particles: 0.15, .clouds: 0.3]),
        p("forest-autumn-gold", "Autumn Gold", .forest, [.water: 0, .season: 2, .timeOfDay: 0.6, .wind: 0.45, .glow: 0.8, .rays: 0.45, .fog: 0.25, .particles: 0.6, .clouds: 0.25]),
        p("forest-winter-snow", "Winter Snowfall", .forest, [.water: 0, .season: 3, .timeOfDay: 0.45, .wind: 0.2, .glow: 0.5, .rays: 0.1, .fog: 0.45, .precipitation: 0.6, .particles: 0, .clouds: 0.8, .saturation: 0.8]),
        p("forest-sunset", "Forest Sunset", .forest, [.water: 0, .season: 1.6, .timeOfDay: 0.73, .wind: 0.25, .glow: 0.9, .rays: 0.8, .fog: 0.3, .particles: 0.3, .clouds: 0.35]),
        p("forest-misty-dawn", "Misty Dawn", .forest, [.water: 0, .season: 0.6, .timeOfDay: 0.27, .wind: 0.15, .glow: 0.55, .rays: 0.4, .fog: 0.85, .particles: 0.1, .clouds: 0.4, .saturation: 0.8]),
        p("forest-firefly-night", "Firefly Night", .forest, [.water: 0, .season: 1.2, .timeOfDay: 0.95, .wind: 0.15, .glow: 0.3, .rays: 0, .fog: 0.35, .particles: 0.8, .clouds: 0.1]),
        p("forest-river", "Forest Stream", .forest, [.season: 1, .timeOfDay: 0.4, .wind: 0.3, .glow: 0.75, .rays: 0.5, .fog: 0.25, .water: 1, .particles: 0.2]),
        // Lake
        p("lake-still-dawn", "Still Lake Dawn", .lake, [.season: 0.5, .timeOfDay: 0.28, .wind: 0.08, .glow: 0.7, .rays: 0.3, .fog: 0.55, .water: 0.3, .clouds: 0.3]),
        p("lake-summer", "Summer Lake", .lake, [.season: 1, .timeOfDay: 0.5, .wind: 0.3, .glow: 0.85, .rays: 0.2, .fog: 0.1, .water: 0.6, .clouds: 0.45]),
        p("lake-autumn", "Autumn Lake", .lake, [.season: 2, .timeOfDay: 0.66, .wind: 0.2, .glow: 0.75, .rays: 0.4, .fog: 0.3, .water: 0.4, .particles: 0.4, .clouds: 0.3]),
        p("lake-frozen-aurora", "Frozen Lake Aurora", .lake, [.season: 3, .timeOfDay: 0.0, .wind: 0.05, .glow: 0.2, .fog: 0.2, .water: 0.1, .aurora: 0.9, .clouds: 0.05, .precipitation: 0.1]),
        // Mountains
        p("mountains-alpine-sunrise", "Alpine Sunrise", .mountains, [.season: 1, .timeOfDay: 0.27, .glow: 0.85, .rays: 0.6, .fog: 0.5, .clouds: 0.3]),
        p("mountains-snow-peaks", "Snow Peaks", .mountains, [.season: 3, .timeOfDay: 0.5, .glow: 0.75, .rays: 0.2, .fog: 0.3, .clouds: 0.4]),
        p("mountains-blue-ridge", "Blue Ridge Evening", .mountains, [.season: 1.5, .timeOfDay: 0.76, .glow: 0.6, .rays: 0.3, .fog: 0.75, .clouds: 0.2, .density: 0.7]),
        p("mountains-storm", "Mountain Storm", .mountains, [.season: 2.4, .timeOfDay: 0.55, .wind: 0.8, .glow: 0.3, .fog: 0.5, .clouds: 0.95, .precipitation: 0.7, .saturation: 0.7]),
        // Sky
        p("sky-golden-hour", "Golden Hour Clouds", .sky, [.timeOfDay: 0.72, .wind: 0.3, .glow: 0.9, .rays: 0.7, .clouds: 0.6]),
        p("sky-starry-night", "Starry Night", .sky, [.timeOfDay: 0.0, .wind: 0.1, .glow: 0.2, .clouds: 0.15, .particles: 0.8]),
        p("sky-northern-lights", "Northern Lights", .sky, [.timeOfDay: 0.97, .wind: 0.2, .glow: 0.3, .clouds: 0.1, .aurora: 1, .particles: 0.6]),
        p("sky-bright-day", "Bright Day", .sky, [.timeOfDay: 0.5, .wind: 0.4, .glow: 0.85, .rays: 0.25, .clouds: 0.45]),
        // Abstract
        p("abstract-worship-glow", "Worship Glow", .abstract, [.colorA: 0.07, .colorB: 0.95, .glow: 0.8, .particles: 0.6, .density: 0.5, .rays: 0.4, .fog: 0.3]),
        p("abstract-deep-blue", "Deep Blue Bokeh", .abstract, [.colorA: 0.6, .colorB: 0.72, .glow: 0.6, .particles: 0.85, .density: 0.6, .rays: 0.2, .fog: 0.2]),
        p("abstract-sunrise-ribbons", "Sunrise Ribbons", .abstract, [.colorA: 0.02, .colorB: 0.12, .glow: 0.85, .particles: 0.35, .density: 0.4, .rays: 0.6, .fog: 0.4]),
        p("abstract-communion-calm", "Calm Reflection", .abstract, [.colorA: 0.75, .colorB: 0.55, .glow: 0.5, .particles: 0.3, .density: 0.3, .speed: 0.4, .rays: 0.2, .fog: 0.5]),
    ]

    public static func named(_ id: String) -> Preset? { all.first { $0.id == id } }
}
