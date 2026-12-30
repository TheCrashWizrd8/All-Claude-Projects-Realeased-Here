import Foundation

/// Where one audio source comes from.
public struct AudioSourceConfig: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case device          // any macOS audio input: USB interface, line in, built-in mic, Dante adapter / DVS
        case processTap      // another app's playback, captured directly (ProPresenter)
        case demo            // a built-in test signal, for trying Vista with no audio connected
    }
    public var id: String
    public var name: String
    public var kind: Kind
    public var deviceUID: String              // .device: Core Audio UID; .processTap: app name to match (e.g. "propresenter")
    public var channels: [Int]                // 1-based channels to listen to (mixed to mono). Empty = all.
    public var gainDB: Float
    public var gateDB: Float
    public var autoRange: Bool
    public var beatSensitivity: Float
    public var enabled: Bool
    public var demoBPM: Float

    public init(id: String = UUID().uuidString, name: String, kind: Kind, deviceUID: String = "", channels: [Int] = [],
                gainDB: Float = 0, gateDB: Float = -55, autoRange: Bool = true, beatSensitivity: Float = 0.5,
                enabled: Bool = true, demoBPM: Float = 76) {
        self.id = id; self.name = name; self.kind = kind; self.deviceUID = deviceUID; self.channels = channels
        self.gainDB = gainDB; self.gateDB = gateDB; self.autoRange = autoRange; self.beatSensitivity = beatSensitivity
        self.enabled = enabled; self.demoBPM = demoBPM
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Audio"
        kind = (try? c.decode(Kind.self, forKey: .kind)) ?? .device
        deviceUID = try c.decodeIfPresent(String.self, forKey: .deviceUID) ?? ""
        channels = try c.decodeIfPresent([Int].self, forKey: .channels) ?? []
        gainDB = try c.decodeIfPresent(Float.self, forKey: .gainDB) ?? 0
        gateDB = try c.decodeIfPresent(Float.self, forKey: .gateDB) ?? -55
        autoRange = try c.decodeIfPresent(Bool.self, forKey: .autoRange) ?? true
        beatSensitivity = try c.decodeIfPresent(Float.self, forKey: .beatSensitivity) ?? 0.5
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        demoBPM = try c.decodeIfPresent(Float.self, forKey: .demoBPM) ?? 76
    }
}

public struct OutputSettings: Codable, Equatable, Sendable {
    public var ndiEnabled = true
    public var ndiName = "Vista"
    public var width = 1920
    public var height = 1080
    public var fps = 30
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        ndiEnabled = try c.decodeIfPresent(Bool.self, forKey: .ndiEnabled) ?? true
        ndiName = try c.decodeIfPresent(String.self, forKey: .ndiName) ?? "Vista"
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 1920
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 1080
        fps = try c.decodeIfPresent(Int.self, forKey: .fps) ?? 30
    }
}

public struct ControlSettings: Codable, Equatable, Sendable {
    public var webEnabled = true
    public var webPort = 8090
    public var oscEnabled = true
    public var oscPort = 8010
    public var midiEnabled = true
    public var midi: [MIDIBinding] = MIDIBinding.defaults
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        webEnabled = try c.decodeIfPresent(Bool.self, forKey: .webEnabled) ?? true
        webPort = try c.decodeIfPresent(Int.self, forKey: .webPort) ?? 8090
        oscEnabled = try c.decodeIfPresent(Bool.self, forKey: .oscEnabled) ?? true
        oscPort = try c.decodeIfPresent(Int.self, forKey: .oscPort) ?? 8010
        midiEnabled = try c.decodeIfPresent(Bool.self, forKey: .midiEnabled) ?? true
        midi = try c.decodeIfPresent([MIDIBinding].self, forKey: .midi) ?? MIDIBinding.defaults
    }
}

/// Everything about one setup, saved as one JSON file.
public struct Show: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version = Show.currentVersion
    public var name = "Untitled show"
    public var customPresets: [Preset] = []
    public var cueList = CueList(cues: SampleCues.forestYear)
    public var routes: [ModRoute] = ModRoute.defaults
    public var reactivity: Float = 1
    public var defaultTransition: Double = 4
    public var sources: [AudioSourceConfig] = [AudioSourceConfig(name: "Demo beat", kind: .demo, enabled: true)]
    public var output = OutputSettings()
    public var control = ControlSettings()
    public var startLook = Look(BuiltInPresets.all[0])

    public init() {}

    public var presets: [Preset] { BuiltInPresets.all + customPresets }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        guard version <= Show.currentVersion else { throw ShowError("This show was saved by a newer Vista (format \(version)). Update Vista to open it.") }
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled show"
        customPresets = try c.decodeIfPresent([Preset].self, forKey: .customPresets) ?? []
        cueList = try c.decodeIfPresent(CueList.self, forKey: .cueList) ?? CueList()
        routes = try c.decodeIfPresent([ModRoute].self, forKey: .routes) ?? ModRoute.defaults
        reactivity = try c.decodeIfPresent(Float.self, forKey: .reactivity) ?? 1
        defaultTransition = try c.decodeIfPresent(Double.self, forKey: .defaultTransition) ?? 4
        sources = try c.decodeIfPresent([AudioSourceConfig].self, forKey: .sources) ?? []
        output = try c.decodeIfPresent(OutputSettings.self, forKey: .output) ?? OutputSettings()
        control = try c.decodeIfPresent(ControlSettings.self, forKey: .control) ?? ControlSettings()
        startLook = try c.decodeIfPresent(Look.self, forKey: .startLook) ?? Look(BuiltInPresets.all[0])
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }
    public static func decode(_ data: Data) throws -> Show {
        do { return try JSONDecoder().decode(Show.self, from: data) }
        catch let e as ShowError { throw e }
        catch { throw ShowError("That file isn't a Vista show, or it's damaged (\(error.localizedDescription)).") }
    }

    /// Finds a preset by id, by name (any case), or by 1-based number in the list.
    public func findPreset(_ text: String) -> Preset? {
        let all = presets
        if let p = all.first(where: { $0.id == text }) { return p }
        if let p = all.first(where: { $0.name.caseInsensitiveCompare(text) == .orderedSame }) { return p }
        if let n = Int(text), all.indices.contains(n - 1) { return all[n - 1] }
        return nil
    }
}

public struct ShowError: LocalizedError, Equatable {
    public let message: String
    public init(_ m: String) { message = m }
    public var errorDescription: String? { message }
}
