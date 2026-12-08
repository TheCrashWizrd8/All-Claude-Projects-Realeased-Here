import Foundation

public enum OSCArg: Equatable {
    case int(Int32), float(Float), string(String), blob([UInt8])
}

public struct OSCMessage: Equatable {
    public var address: String
    public var args: [OSCArg]
    public init(_ address: String, _ args: [OSCArg] = []) { self.address = address; self.args = args }
}

public enum OSC {
    private static func pad(_ d: inout [UInt8]) { while d.count % 4 != 0 { d.append(0) } }
    private static func str(_ s: String) -> [UInt8] { var d = Array(s.utf8) + [0]; pad(&d); return d }
    private static func be32(_ v: UInt32) -> [UInt8] { [UInt8(v >> 24), UInt8((v >> 16) & 255), UInt8((v >> 8) & 255), UInt8(v & 255)] }

    public static func encode(_ m: OSCMessage) -> [UInt8] {
        var tags = ","
        var body: [UInt8] = []
        for a in m.args {
            switch a {
            case .int(let v): tags += "i"; body += be32(UInt32(bitPattern: v))
            case .float(let v): tags += "f"; body += be32(v.bitPattern)
            case .string(let s): tags += "s"; body += str(s)
            case .blob(let b): tags += "b"; var x = be32(UInt32(b.count)) + b; pad(&x); body += x
            }
        }
        return str(m.address) + str(tags) + body
    }

    /// One bundle so the desk applies every change together.
    public static func bundle(_ msgs: [OSCMessage]) -> [UInt8] {
        var d = str("#bundle") + [0, 0, 0, 0, 0, 0, 0, 1]      // timetag 1 = immediately
        for m in msgs { let e = encode(m); d += be32(UInt32(e.count)) + e }
        return d
    }

    public static func decode(_ d: [UInt8]) -> OSCMessage? {
        var i = 0
        func readStr() -> String? {
            guard let end = d[i...].firstIndex(of: 0) else { return nil }
            let s = String(decoding: d[i..<end], as: UTF8.self)
            i = (end + 4) & ~3; return s
        }
        guard !d.isEmpty, d[0] == 0x2F, let addr = readStr() else { return nil }
        guard i < d.count, let tags = readStr(), tags.hasPrefix(",") else { return OSCMessage(addr) }
        var args: [OSCArg] = []
        func u32() -> UInt32? {
            guard i + 4 <= d.count else { return nil }
            defer { i += 4 }
            return UInt32(d[i]) << 24 | UInt32(d[i+1]) << 16 | UInt32(d[i+2]) << 8 | UInt32(d[i+3])
        }
        for t in tags.dropFirst() {
            switch t {
            case "i": guard let v = u32() else { return nil }; args.append(.int(Int32(bitPattern: v)))
            case "f": guard let v = u32() else { return nil }; args.append(.float(Float(bitPattern: v)))
            case "s": guard let s = readStr() else { return nil }; args.append(.string(s))
            case "b":
                guard let n = u32(), i + Int(n) <= d.count else { return nil }
                args.append(.blob(Array(d[i..<(i + Int(n))]))); i = (i + Int(n) + 3) & ~3
            default: return OSCMessage(addr, args)
            }
        }
        return OSCMessage(addr, args)
    }

    /// X32/M32 meter blob: int32 little-endian count, then that many little-endian float32s (1.0 = 0 dBFS).
    /// NOTE: layout from community X32 OSC docs; verify against the real desk.
    public static func meterValues(fromBlob b: [UInt8]) -> [Float] {
        guard b.count >= 4 else { return [] }
        let n = Int(UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24)
        var out: [Float] = []
        for k in 0..<n where 4 + k * 4 + 4 <= b.count {
            let o = 4 + k * 4
            out.append(Float(bitPattern: UInt32(b[o]) | UInt32(b[o+1]) << 8 | UInt32(b[o+2]) << 16 | UInt32(b[o+3]) << 24))
        }
        return out
    }
}
