import Foundation

public enum CueLayer: String { case audio, presentation, announcement }

public struct CueEvent: Equatable {
    public var layer: CueLayer
    public var name: String
    public var filePath: String?        // present only if this ProPresenter version reports one
    public var duration: Double?
    public init(layer: CueLayer, name: String, filePath: String?, duration: Double?) { self.layer = layer; self.name = name; self.filePath = filePath; self.duration = duration }
}

/// Turns the `transport/<layer>/current` updates into "a new cue started" events.
public struct CueTracker {
    private var last: [CueLayer: (name: String, playing: Bool)] = [:]
    public init() {}

    public static func layer(forURL url: String) -> CueLayer? {
        let u = url.hasPrefix("/v1/") ? String(url.dropFirst(4)) : (url.hasPrefix("/") ? String(url.dropFirst()) : url)
        switch u {
        case "transport/audio/current": return .audio
        case "transport/presentation/current": return .presentation
        case "transport/announcement/current": return .announcement
        default: return nil
        }
    }

    /// Returns an event when a layer starts playing something new (or starts the same thing again after stopping).
    public mutating func handle(_ u: StatusUpdate) -> CueEvent? {
        guard let layer = Self.layer(forURL: u.url), let d = u.data else { return nil }
        let playing = (d["is_playing"] as? Bool) ?? false
        let name = (d["name"] as? String) ?? ""
        defer { last[layer] = (name, playing) }
        guard playing, !name.isEmpty else { return nil }
        if let p = last[layer], p.playing, p.name == name { return nil }
        return CueEvent(layer: layer, name: name, filePath: Self.findPath(in: d), duration: (d["duration"] as? Double) ?? (d["duration"] as? Int).map(Double.init))
    }

    /// The documented fields are is_playing/name/duration. If this ProPresenter version also reports where the file is,
    /// pick it up (a few likely key names, one level deep); otherwise the caller matches by name.
    static func findPath(in d: [String: Any]) -> String? {
        let keys = ["path", "file_path", "filepath", "file", "url", "location", "media_path", "filename"]
        func pick(_ dict: [String: Any]) -> String? {
            for k in keys { if let s = dict[k] as? String, s.contains("/") { return s.hasPrefix("file://") ? URL(string: s)?.path : s } }
            return nil
        }
        if let p = pick(d) { return p }
        for v in d.values { if let sub = v as? [String: Any], let p = pick(sub) { return p } }
        return nil
    }
}
