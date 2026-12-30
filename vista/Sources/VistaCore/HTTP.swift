import Foundation

/// A tiny HTTP/1.1 request parser for the built-in web panel (LAN only, one request per connection).
public struct HTTPRequest: Equatable, Sendable {
    public var method: String
    public var path: String
    public var query: [String: String]
    public var headers: [String: String]      // lower-cased names
    public var body: [UInt8]

    public static let maxSize = 64 * 1024

    public enum Result: Equatable { case incomplete, invalid, request(HTTPRequest) }

    public static func parse(_ data: [UInt8]) -> Result {
        if data.count > maxSize { return .invalid }
        let sep: [UInt8] = [13, 10, 13, 10]
        guard let headEnd = find(sep, in: data) else { return data.count > 8192 ? .invalid : .incomplete }
        let head = String(decoding: data[..<headEnd], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ")
        guard start.count >= 2 else { return .invalid }
        var headers: [String: String] = [:]
        for l in lines {
            guard let c = l.firstIndex(of: ":") else { continue }
            headers[l[..<c].trimmingCharacters(in: .whitespaces).lowercased()] = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        guard length >= 0, length <= maxSize else { return .invalid }
        let bodyStart = headEnd + 4
        if data.count - bodyStart < length { return .incomplete }
        let target = String(start[1])
        var path = target, query: [String: String] = [:]
        if let q = target.firstIndex(of: "?") {
            path = String(target[..<q])
            for pair in target[target.index(after: q)...].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                let k = decode(kv[0]); let v = kv.count > 1 ? decode(kv[1]) : ""
                query[k] = v
            }
        }
        return .request(HTTPRequest(method: String(start[0]).uppercased(), path: decode(path), query: query, headers: headers,
                                    body: Array(data[bodyStart..<(bodyStart + length)])))
    }

    static func decode(_ s: String) -> String {
        (s.replacingOccurrences(of: "+", with: " ").removingPercentEncoding) ?? s
    }

    static func find(_ needle: [UInt8], in hay: [UInt8]) -> Int? {
        guard hay.count >= needle.count else { return nil }
        for i in 0...(hay.count - needle.count) where hay[i] == needle[0] {
            if Array(hay[i..<(i + needle.count)]) == needle { return i }
        }
        return nil
    }
}

public enum HTTPResponse {
    public static func make(status: Int, type: String, body: [UInt8], extraHeaders: [String: String] = [:]) -> [UInt8] {
        let reason = [200: "OK", 204: "No Content", 400: "Bad Request", 404: "Not Found", 405: "Method Not Allowed", 413: "Payload Too Large", 500: "Internal Server Error"][status] ?? "OK"
        var h = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\nCache-Control: no-store\r\n"
        for (k, v) in extraHeaders.sorted(by: { $0.key < $1.key }) { h += "\(k): \(v)\r\n" }
        h += "\r\n"
        return Array(h.utf8) + body
    }
    public static func json<T: Encodable>(_ v: T, status: Int = 200) -> [UInt8] {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        let data = (try? e.encode(v)) ?? Data("{}".utf8)
        return make(status: status, type: "application/json", body: Array(data))
    }
    public static func text(_ s: String, status: Int) -> [UInt8] {
        make(status: status, type: "text/plain; charset=utf-8", body: Array(s.utf8))
    }
}

/// What the web panel sends: an OSC-style address and arguments, e.g. {"address":"/vista/go"}.
public struct WebCommand: Codable, Equatable, Sendable {
    public var address: String
    public var args: [String]?
    public var numbers: [Float]?

    public var message: OSCMessage {
        var a: [OSCArg] = (args ?? []).map { .string($0) }
        a += (numbers ?? []).map { .float($0) }
        return OSCMessage(address, a)
    }
}
