import CoreMIDI
import Foundation
import Network
import VistaCore

/// The web panel (HTTP on the LAN), OSC (UDP) and MIDI. Every input becomes a ControlCommand on the engine's state.
@MainActor
final class RemoteControl {
    private weak var engine: Engine?
    private var web: NWListener?
    private var osc: NWListener?
    private var midiClient = MIDIClientRef()
    private var midiPort = MIDIPortRef()
    private var settings = ControlSettings()
    private(set) var webStatus = "Off"
    private(set) var oscStatus = "Off"
    private(set) var midiStatus = "Off"
    private let core: Locked<VistaState>
    private let bindings = Locked<[MIDIBinding]>([])
    private let netQueue = DispatchQueue(label: "vista.remote")

    init(engine: Engine) {
        self.engine = engine
        core = engine.core
    }

    func apply(_ c: ControlSettings) {
        let old = settings
        settings = c
        bindings.with { $0 = c.midi }
        if c.webEnabled != old.webEnabled || c.webPort != old.webPort || web == nil { startWeb() }
        if c.oscEnabled != old.oscEnabled || c.oscPort != old.oscPort || osc == nil { startOSC() }
        if c.midiEnabled != old.midiEnabled || midiClient == 0 { startMIDI() }
    }

    // MARK: Shared command path (any thread)

    nonisolated private static func run(_ cmd: ControlCommand, core: Locked<VistaState>) {
        core.with { _ = $0.perform(cmd) }
    }

    // MARK: Web panel

    private func startWeb() {
        web?.cancel(); web = nil
        guard settings.webEnabled, let port = NWEndpoint.Port(rawValue: UInt16(clamping: settings.webPort)) else { webStatus = "Off"; return }
        do {
            let l = try NWListener(using: .tcp, on: port)
            let core = self.core
            let eng = WeakEngine.optional(engine)
            l.newConnectionHandler = { conn in
                conn.start(queue: DispatchQueue.global(qos: .userInitiated))
                Self.readHTTP(conn, buffer: [], core: core, engine: eng.engine)
            }
            l.stateUpdateHandler = { [weak self] st in
                Task { @MainActor in
                    switch st {
                    case .ready: self?.webStatus = "On, port \(port.rawValue)"
                    case .failed(let e): self?.webStatus = "Couldn't open port \(port.rawValue): \(e.localizedDescription)"
                    default: break
                    }
                }
            }
            l.start(queue: netQueue)
            web = l
        } catch { webStatus = "Couldn't open port \(settings.webPort): \(error.localizedDescription)" }
    }

    nonisolated private static func readHTTP(_ conn: NWConnection, buffer: [UInt8], core: Locked<VistaState>, engine: Engine?) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, done, error in
            var buf = buffer
            if let data { buf += data }
            switch HTTPRequest.parse(buf) {
            case .incomplete where !done && error == nil:
                readHTTP(conn, buffer: buf, core: core, engine: engine)
            case .request(let req):
                let resp = respond(req, core: core, engine: engine)
                conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
            default:
                conn.send(content: Data(HTTPResponse.text("Bad request", status: 400)), completion: .contentProcessed { _ in conn.cancel() })
            }
        }
    }

    nonisolated private static func respond(_ r: HTTPRequest, core: Locked<VistaState>, engine: Engine?) -> Data {
        func state() -> [UInt8] {
            let snap = core.with { StateSnapshot($0) }
            return HTTPResponse.json(snap)
        }
        switch (r.method, r.path) {
        case ("GET", "/"), ("GET", "/index.html"):
            return Data(HTTPResponse.make(status: 200, type: "text/html; charset=utf-8", body: Array(WebPanel.html.utf8)))
        case ("GET", "/api/state"):
            return Data(state())
        case ("POST", "/api/command"):
            guard let cmd = try? JSONDecoder().decode(WebCommand.self, from: Data(r.body)),
                  let c = ControlCommand.parse(cmd.message) else {
                return Data(HTTPResponse.text("Unknown command", status: 400))
            }
            run(c, core: core)
            return Data(state())
        case ("GET", "/preview.jpg"):
            guard let jpg = engine?.previewJPEG() else { return Data(HTTPResponse.text("No picture yet", status: 404)) }
            return Data(HTTPResponse.make(status: 200, type: "image/jpeg", body: Array(jpg)))
        case (_, "/api/command"):
            return Data(HTTPResponse.text("Use POST", status: 405))
        default:
            return Data(HTTPResponse.text("Not found", status: 404))
        }
    }

    // MARK: OSC

    private func startOSC() {
        osc?.cancel(); osc = nil
        guard settings.oscEnabled, let port = NWEndpoint.Port(rawValue: UInt16(clamping: settings.oscPort)) else { oscStatus = "Off"; return }
        do {
            let l = try NWListener(using: .udp, on: port)
            let core = self.core
            l.newConnectionHandler = { conn in
                conn.start(queue: DispatchQueue.global(qos: .userInitiated))
                Self.readOSC(conn, core: core)
            }
            l.stateUpdateHandler = { [weak self] st in
                Task { @MainActor in
                    switch st {
                    case .ready: self?.oscStatus = "Listening on UDP port \(port.rawValue)"
                    case .failed(let e): self?.oscStatus = "Couldn't open UDP port \(port.rawValue): \(e.localizedDescription)"
                    default: break
                    }
                }
            }
            l.start(queue: netQueue)
            osc = l
        } catch { oscStatus = "Couldn't open UDP port \(settings.oscPort): \(error.localizedDescription)" }
    }

    nonisolated private static func readOSC(_ conn: NWConnection, core: Locked<VistaState>) {
        conn.receiveMessage { data, _, _, error in
            if let data { for m in OSC.decode(Array(data)) { if let c = ControlCommand.parse(m) { run(c, core: core) } } }
            if error == nil { readOSC(conn, core: core) } else { conn.cancel() }
        }
    }

    // MARK: MIDI

    private func startMIDI() {
        if midiPort != 0 { MIDIPortDispose(midiPort); midiPort = 0 }
        if midiClient != 0 { MIDIClientDispose(midiClient); midiClient = 0 }
        guard settings.midiEnabled else { midiStatus = "Off"; return }
        let weakEng = WeakEngine.optional(engine)
        var st = MIDIClientCreateWithBlock("Vista" as CFString, &midiClient) { note in
            if note.pointee.messageID == .msgSetupChanged { Task { @MainActor in weakEng.engine?.remote?.connectMIDISources() } }
        }
        guard st == noErr else { midiStatus = "MIDI unavailable (error \(st))"; return }
        let core = self.core, bindings = self.bindings
        st = MIDIInputPortCreateWithProtocol(midiClient, "Vista in" as CFString, ._1_0, &midiPort) { list, _ in
            var bytes: [UInt8] = []
            let packets = list.unsafeSequence()
            for p in packets {
                // Read only this packet's words, straight from the list (packets are variable length).
                let count = min(Int(p.pointee.wordCount), 64)
                let base = UnsafeRawPointer(p) + (MemoryLayout<MIDIEventPacket>.offset(of: \MIDIEventPacket.words) ?? 12)
                do {
                    for i in 0..<count {
                        let w = base.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)
                        // MIDI 1.0 channel voice messages in UMP: type 0x2, status in bits 16–23.
                        guard (w >> 28) == 0x2 else { continue }
                        let status = UInt8((w >> 16) & 0xFF), d1 = UInt8((w >> 8) & 0x7F), d2 = UInt8(w & 0x7F)
                        let type = status & 0xF0
                        bytes += (type == 0xC0 || type == 0xD0) ? [status, d1] : [status, d1, d2]
                    }
                }
            }
            guard !bytes.isEmpty else { return }
            Task { @MainActor in
                guard let e = weakEng.engine else { return }
                e.noteMIDI(Self.describe(bytes))
                if let id = e.learnMIDI { e.learnMIDI = nil; e.learned(bytes, bindingID: id); return }
                for c in MIDIBinding.commands(for: bytes, bindings: bindings.get) { Self.run(c, core: core) }
            }
        }
        guard st == noErr else { midiStatus = "MIDI unavailable (error \(st))"; return }
        connectMIDISources()
    }

    func connectMIDISources() {
        guard midiPort != 0 else { return }
        let n = MIDIGetNumberOfSources()
        var names: [String] = []
        for i in 0..<n {
            let src = MIDIGetSource(i)
            MIDIPortConnectSource(midiPort, src, nil)
            var name: Unmanaged<CFString>?
            if MIDIObjectGetStringProperty(src, kMIDIPropertyDisplayName, &name) == noErr, let s = name?.takeRetainedValue() { names.append(s as String) }
        }
        midiStatus = names.isEmpty ? "On, no MIDI devices connected" : "Listening to " + names.joined(separator: ", ")
    }

    nonisolated static func describe(_ bytes: [UInt8]) -> String {
        guard let s = bytes.first else { return "" }
        let ch = Int(s & 0x0F) + 1
        switch s & 0xF0 {
        case 0x90 where bytes.count > 2: return "Note \(bytes[1]) on, channel \(ch)"
        case 0x80 where bytes.count > 2: return "Note \(bytes[1]) off, channel \(ch)"
        case 0xB0 where bytes.count > 2: return "Controller \(bytes[1]) = \(bytes[2]), channel \(ch)"
        case 0xC0 where bytes.count > 1: return "Program \(bytes[1]), channel \(ch)"
        default: return bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        }
    }

    /// Network addresses the web panel can be reached on.
    nonisolated static func addresses() -> [String] {
        var out: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let a = p.pointee
            guard let sa = a.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: a.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                out.append(String(cString: host))
            }
        }
        return out
    }
}

extension Engine {
    /// MIDI learn: the next message received sets this binding's trigger.
    func learned(_ bytes: [UInt8], bindingID: String) {
        guard let s = bytes.first else { return }
        var c = show.control
        guard let i = c.midi.firstIndex(where: { $0.id == bindingID }) else { return }
        let ch = Int(s & 0x0F) + 1
        switch s & 0xF0 {
        case 0x90: c.midi[i].kind = .note; c.midi[i].number = Int(bytes.count > 1 ? bytes[1] : 0)
        case 0xB0: c.midi[i].kind = .cc; c.midi[i].number = Int(bytes.count > 1 ? bytes[1] : 0)
        case 0xC0: c.midi[i].kind = .program; c.midi[i].number = 0
        default: return
        }
        c.midi[i].channel = ch
        setControl(c)
    }
}
