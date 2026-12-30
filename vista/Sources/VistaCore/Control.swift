import Foundation

/// Everything an operator can do remotely. Keyboard, web panel, OSC and MIDI all end up here.
public enum ControlCommand: Equatable, Sendable {
    case go, back, reset
    case cue(Int)                                   // 1-based
    case preset(String, seconds: Double?)           // id, name, or 1-based number
    case param(ParamID, Float, seconds: Double?)
    case paramNormalized(ParamID, Float)            // 0…1 of the setting's range (MIDI faders)
    case blackout(Bool?)                            // nil = toggle
    case freeze(Bool?)
    case reactivity(Float)
    case transition(Double)                         // default transition seconds

    /// OSC-style addresses, e.g. /vista/go, /vista/cue 3, /vista/preset "Autumn Gold", /vista/param/wind 0.7 2
    public static func parse(_ m: OSCMessage) -> ControlCommand? {
        var parts = m.address.lowercased().split(separator: "/").map(String.init)
        if parts.first == "vista" { parts.removeFirst() }
        guard let head = parts.first else { return nil }
        let a = m.args
        func f(_ i: Int) -> Float? { a.indices.contains(i) ? a[i].float : nil }
        func secs(_ i: Int) -> Double? { f(i).map(Double.init) }
        func flag() -> Bool? { f(0).map { $0 >= 0.5 } }
        switch head {
        case "go": return (f(0) ?? 1) >= 0.5 ? .go : nil      // ignore button releases (value 0)
        case "back": return (f(0) ?? 1) >= 0.5 ? .back : nil
        case "reset": return .reset
        case "cue":
            if parts.count > 1, let n = Int(parts[1]) { return .cue(n) }
            if let v = f(0) { return .cue(Int(v)) }
            return nil
        case "preset":
            if parts.count > 1 {
                // Keep the original case of names in the address.
                let original = m.address.split(separator: "/").map(String.init)
                return .preset(original.last ?? parts[1], seconds: secs(0))
            }
            guard let first = a.first else { return nil }
            return .preset(first.text, seconds: secs(1))
        case "param":
            guard parts.count > 1, let p = ParamID(key: parts[1]), let v = f(0) else { return nil }
            return .param(p, v, seconds: secs(1))
        case "fader":
            guard parts.count > 1, let p = ParamID(key: parts[1]), let v = f(0) else { return nil }
            return .paramNormalized(p, v)
        case "blackout": return .blackout(flag())
        case "freeze": return .freeze(flag())
        case "reactivity": return f(0).map { .reactivity(min(max($0, 0), 1)) }
        case "transition", "fade": return f(0).map { .transition(max(0, Double($0))) }
        default: return nil
        }
    }

    public var description: String {
        switch self {
        case .go: "GO"; case .back: "Back"; case .reset: "Reset cue list"
        case .cue(let n): "Cue \(n)"
        case .preset(let p, _): "Preset \(p)"
        case .param(let p, let v, _): "\(p.label) → \(ParamFormat.value(p, v))"
        case .paramNormalized(let p, let v): "\(p.label) fader \(Int(v * 100))%"
        case .blackout(let b): b == nil ? "Blackout toggle" : (b! ? "Blackout on" : "Blackout off")
        case .freeze(let b): b == nil ? "Freeze toggle" : (b! ? "Freeze on" : "Freeze off")
        case .reactivity(let v): "Audio reactivity \(Int(v * 100))%"
        case .transition(let s): "Transition \(ParamFormat.seconds(s))"
        }
    }
}

/// One MIDI control mapped to a command. `address` uses the OSC-style addresses above.
/// Notes fire on note-on; controllers send their value (0…1) as the argument, e.g. "/vista/fader/wind".
public struct MIDIBinding: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case note, cc, program }
    public var id: String
    public var kind: Kind
    public var channel: Int                 // 1–16, 0 = any
    public var number: Int                  // note or controller number (ignored for program: program = cue number)
    public var address: String
    public var argument: String             // optional fixed argument, e.g. a preset name

    public init(id: String = UUID().uuidString, kind: Kind, channel: Int = 0, number: Int, address: String, argument: String = "") {
        self.id = id; self.kind = kind; self.channel = channel; self.number = number; self.address = address; self.argument = argument
    }

    public static let defaults: [MIDIBinding] = [
        MIDIBinding(kind: .note, number: 60, address: "/vista/go"),          // middle C
        MIDIBinding(kind: .note, number: 59, address: "/vista/back"),
        MIDIBinding(kind: .note, number: 62, address: "/vista/blackout"),
        MIDIBinding(kind: .program, number: 0, address: "/vista/cue"),       // program change n → cue n+1
        MIDIBinding(kind: .cc, number: 1, address: "/vista/reactivity"),      // mod wheel
    ]

    /// Turns raw MIDI bytes into commands using `bindings`. Handles running status-free 3-byte and 2-byte messages.
    public static func commands(for bytes: [UInt8], bindings: [MIDIBinding]) -> [ControlCommand] {
        var out: [ControlCommand] = []
        var i = 0
        while i < bytes.count {
            let status = bytes[i]
            guard status & 0x80 != 0 else { i += 1; continue }
            let type = status & 0xF0, ch = Int(status & 0x0F) + 1
            let len = (type == 0xC0 || type == 0xD0) ? 2 : (status >= 0xF0 ? 1 : 3)
            guard i + len <= bytes.count else { break }
            let d1 = len > 1 ? Int(bytes[i + 1]) : 0, d2 = len > 2 ? Int(bytes[i + 2]) : 0
            for b in bindings where b.channel == 0 || b.channel == ch {
                var msg: OSCMessage?
                switch (b.kind, type) {
                case (.note, 0x90) where d1 == b.number && d2 > 0:
                    msg = OSCMessage(b.address, b.argument.isEmpty ? [] : [.string(b.argument)])
                case (.cc, 0xB0) where d1 == b.number:
                    let v = OSCArg.float(Float(d2) / 127)
                    msg = OSCMessage(b.address, b.argument.isEmpty ? [v] : [.string(b.argument), v])
                    if b.address.lowercased().hasSuffix("/go") || b.address.lowercased().hasSuffix("/back") {
                        msg = d2 >= 64 ? OSCMessage(b.address) : nil       // CC buttons: press only
                    }
                case (.program, 0xC0):
                    msg = OSCMessage(b.address, [.int(Int32(d1 + 1))])
                default: break
                }
                if let msg, let c = ControlCommand.parse(msg) { out.append(c) }
            }
            i += len
        }
        return out
    }
}
