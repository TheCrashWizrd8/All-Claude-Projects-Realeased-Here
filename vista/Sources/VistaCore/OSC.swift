import Foundation

public enum OSCArg: Equatable, Sendable {
    case int(Int32), float(Float), string(String), bool(Bool)

    public var float: Float? {
        switch self {
        case .int(let i): Float(i); case .float(let f): f; case .bool(let b): b ? 1 : 0
        case .string(let s): Float(s)
        }
    }
    public var text: String {
        switch self {
        case .int(let i): String(i); case .float(let f): String(f); case .bool(let b): b ? "1" : "0"; case .string(let s): s
        }
    }
}

public struct OSCMessage: Equatable, Sendable {
    public var address: String
    public var args: [OSCArg]
    public init(_ address: String, _ args: [OSCArg] = []) { self.address = address; self.args = args }
}

/// OSC 1.0 packets: messages and bundles, with i f s T F types.
public enum OSC {
    public static func decode(_ data: [UInt8]) -> [OSCMessage] {
        var out: [OSCMessage] = []
        decode(data[...], into: &out, depth: 0)
        return out
    }

    private static func decode(_ d: ArraySlice<UInt8>, into out: inout [OSCMessage], depth: Int) {
        guard depth < 8, !d.isEmpty else { return }
        var i = d.startIndex
        guard let first = readString(d, &i) else { return }
        if first == "#bundle" {
            i += 8                                           // timetag (we act immediately)
            while i + 4 <= d.endIndex {
                let size = Int(readInt(d, &i) ?? 0)
                guard size > 0, i + size <= d.endIndex else { return }
                decode(d[i..<(i + size)], into: &out, depth: depth + 1)
                i += size
            }
            return
        }
        guard first.hasPrefix("/") else { return }
        var args: [OSCArg] = []
        if i < d.endIndex, let tags = readString(d, &i), tags.hasPrefix(",") {
            for t in tags.dropFirst() {
                switch t {
                case "i": guard let v = readInt(d, &i) else { return }; args.append(.int(v))
                case "f": guard let v = readInt(d, &i) else { return }; args.append(.float(Float(bitPattern: UInt32(bitPattern: v))))
                case "s": guard let v = readString(d, &i) else { return }; args.append(.string(v))
                case "T": args.append(.bool(true))
                case "F": args.append(.bool(false))
                default: out.append(OSCMessage(first, args)); return    // unknown type: keep what we understood
                }
            }
        }
        out.append(OSCMessage(first, args))
    }

    private static func readInt(_ d: ArraySlice<UInt8>, _ i: inout Int) -> Int32? {
        guard i + 4 <= d.endIndex else { return nil }
        let v = UInt32(d[i]) << 24 | UInt32(d[i + 1]) << 16 | UInt32(d[i + 2]) << 8 | UInt32(d[i + 3])
        i += 4
        return Int32(bitPattern: v)
    }

    private static func readString(_ d: ArraySlice<UInt8>, _ i: inout Int) -> String? {
        guard let end = d[i...].firstIndex(of: 0) else { return nil }
        let s = String(decoding: d[i..<end], as: UTF8.self)
        i = end + 1
        while (i - d.startIndex) % 4 != 0 { i += 1 }
        if i > d.endIndex { i = d.endIndex }
        return s
    }

    public static func encode(_ m: OSCMessage) -> [UInt8] {
        var out: [UInt8] = []
        func str(_ s: String) { out += Array(s.utf8); out.append(0); while out.count % 4 != 0 { out.append(0) } }
        func int(_ v: UInt32) { out += [UInt8(v >> 24), UInt8(v >> 16 & 0xff), UInt8(v >> 8 & 0xff), UInt8(v & 0xff)] }
        str(m.address)
        str("," + m.args.map { a -> String in
            switch a { case .int: "i"; case .float: "f"; case .string: "s"; case .bool(let b): b ? "T" : "F" }
        }.joined())
        for a in m.args {
            switch a {
            case .int(let v): int(UInt32(bitPattern: v))
            case .float(let v): int(v.bitPattern)
            case .string(let v): str(v)
            case .bool: break
            }
        }
        return out
    }
}
