import Foundation
import LevelerCore

struct Preset: Codable, Identifiable, Hashable {
    var name: String
    var settings: LevelerSettings
    var id: String { name }
    static func == (a: Preset, b: Preset) -> Bool { a.name == b.name }
    func hash(into h: inout Hasher) { h.combine(name) }
}

enum PresetStore {
    private static let key = "presets"
    static func load() -> [Preset] {
        guard let d = UserDefaults.standard.data(forKey: key), let p = try? JSONDecoder().decode([Preset].self, from: d) else { return [] }
        return p
    }
    static func save(_ p: [Preset]) { if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: key) } }
}
