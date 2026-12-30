import Foundation

/// One step of a service: load a preset, and/or change some settings, over a number of seconds.
/// With no preset, the cue keeps whatever is on screen and only changes the listed settings (e.g. "season → winter").
public struct Cue: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var presetID: String?
    public var changes: [String: Float]       // ParamID key → value
    public var seconds: Double
    public var easing: Easing
    public var notes: String

    public init(id: String = UUID().uuidString, name: String, presetID: String? = nil, changes: [ParamID: Float] = [:],
                seconds: Double = 4, easing: Easing = .smooth, notes: String = "") {
        self.id = id; self.name = name; self.presetID = presetID
        self.changes = Dictionary(uniqueKeysWithValues: changes.map { ($0.key.key, $0.value) })
        self.seconds = seconds; self.easing = easing; self.notes = notes
    }

    public var typedChanges: [ParamID: Float] {
        var r: [ParamID: Float] = [:]
        for (k, v) in changes { if let p = ParamID(key: k) { r[p] = v } }
        return r
    }

    /// A one-line description for the cue list.
    public func summary(presets: [Preset]) -> String {
        var parts: [String] = []
        if let pid = presetID { parts.append(presets.first { $0.id == pid }?.name ?? "missing preset") }
        let ch = typedChanges.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key.label) \(ParamFormat.value($0.key, $0.value))" }
        parts += ch
        if parts.isEmpty { parts.append("no change") }
        return parts.joined(separator: ", ") + " · \(ParamFormat.seconds(seconds))"
    }
}

public enum ParamFormat {
    public static let seasonNames = ["Spring", "Summer", "Autumn", "Winter"]
    public static func season(_ v: Float) -> String {
        // Between two seasons it reads "Late spring" or "Early summer".
        let w = v.truncatingRemainder(dividingBy: 4) < 0 ? v.truncatingRemainder(dividingBy: 4) + 4 : v.truncatingRemainder(dividingBy: 4)
        let lower = Int(w.rounded(.down)) % 4, frac = w - w.rounded(.down)
        if frac < 0.08 { return seasonNames[lower] }
        if frac > 0.92 { return seasonNames[(lower + 1) % 4] }
        return frac < 0.5 ? "Late " + seasonNames[lower].lowercased() : "Early " + seasonNames[(lower + 1) % 4].lowercased()
    }
    public static func timeOfDay(_ v: Float) -> String {
        let minutes = Int((v * 24 * 60).rounded()) % (24 * 60)
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
    public static func value(_ p: ParamID, _ v: Float) -> String {
        switch p {
        case .season: return season(v)
        case .timeOfDay: return timeOfDay(v)
        case .hue, .colorA, .colorB: return String(format: "%.2f", v)
        default: return "\(Int((v * 100).rounded()))%"
        }
    }
    public static func seconds(_ s: Double) -> String {
        s == 0 ? "cut" : (s == s.rounded() ? "\(Int(s)) s" : String(format: "%.1f s", s))
    }
}

/// The running order. `position` is the cue that was last fired (-1 before the first GO).
public struct CueList: Codable, Equatable, Sendable {
    public var cues: [Cue]
    public var position: Int

    public init(cues: [Cue] = [], position: Int = -1) { self.cues = cues; self.position = position }

    public var current: Cue? { cues.indices.contains(position) ? cues[position] : nil }
    public var next: Cue? { cues.indices.contains(position + 1) ? cues[position + 1] : nil }

    /// Advances and returns the cue to fire, or nil at the end of the list.
    public mutating func go() -> Cue? {
        guard position + 1 < cues.count else { return nil }
        position += 1
        return cues[position]
    }
    /// Steps back and returns that cue to fire again (so BACK restores the previous look).
    public mutating func back() -> Cue? {
        guard position > 0 else { position = -1; return nil }
        position -= 1
        return cues[position]
    }
    public mutating func jump(to index: Int) -> Cue? {
        guard cues.indices.contains(index) else { return nil }
        position = index
        return cues[index]
    }
    public mutating func reset() { position = -1 }

    public mutating func move(from: Int, to: Int) {
        guard cues.indices.contains(from), to >= 0, to <= cues.count else { return }
        let firedID = current?.id
        let c = cues.remove(at: from)
        cues.insert(c, at: to > from ? to - 1 : to)
        if let firedID { position = cues.firstIndex { $0.id == firedID } ?? -1 }
    }
    public mutating func remove(at index: Int) {
        guard cues.indices.contains(index) else { return }
        cues.remove(at: index)
        if index < position { position -= 1 } else if index == position { position = min(position, cues.count - 1) }
        if position >= cues.count { position = cues.count - 1 }
    }
}

public extension Cue {
    /// The look a cue produces, starting from what's on screen.
    func look(from current: Look, presets: [Preset]) -> Look {
        var l = current
        if let pid = presetID, let p = presets.first(where: { $0.id == pid }) { l = Look(p) }
        for (k, v) in typedChanges { l.params[k] = v }
        if !typedChanges.isEmpty && presetID == nil { l.presetID = nil }
        return l
    }
}

/// A sample running order that shows off the seasons, used for new shows.
public enum SampleCues {
    public static let forestYear: [Cue] = [
        Cue(name: "Pre-service", presetID: "forest-misty-dawn", seconds: 0),
        Cue(name: "Welcome", presetID: "forest-spring-morning", seconds: 8),
        Cue(name: "Worship: summer", changes: [.season: 1, .timeOfDay: 0.5, .particles: 0.15], seconds: 20),
        Cue(name: "Worship: autumn", changes: [.season: 2, .timeOfDay: 0.62, .particles: 0.6, .wind: 0.45], seconds: 20),
        Cue(name: "Reflection: winter", changes: [.season: 3, .precipitation: 0.6, .particles: 0, .glow: 0.5, .fog: 0.45], seconds: 25),
        Cue(name: "Sermon (calm)", presetID: "lake-still-dawn", seconds: 10),
        Cue(name: "Response", presetID: "abstract-worship-glow", seconds: 6),
        Cue(name: "Sending", presetID: "forest-sunset", seconds: 10),
    ]
}
