import Foundation

/// One message from ProPresenter's `/v1/status/updates` stream: `{"url": "...", "data": ...}`.
public struct StatusUpdate {
    public let url: String
    public let data: [String: Any]?
    public let raw: String
    public init(url: String, data: [String: Any]?, raw: String) { self.url = url; self.data = data; self.raw = raw }
}

/// Splits the streamed bytes into messages. ProPresenter separates them with a blank line (CRLF CRLF).
/// Tolerant of messages split across network chunks, and of one-JSON-per-line framing.
public struct StatusStreamParser {
    private var buffer = Data()
    public init() {}

    public mutating func feed(_ bytes: Data) -> [StatusUpdate] {
        buffer.append(bytes)
        var out: [StatusUpdate] = []
        let sep = Data("\r\n\r\n".utf8)
        while let r = buffer.range(of: sep) {
            let part = buffer.subdata(in: buffer.startIndex..<r.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<r.upperBound)
            out += Self.parse(part)
        }
        // A complete JSON object with no separator yet (some firmware/versions) is accepted once it parses.
        if !buffer.isEmpty, let u = Self.parseOne(buffer) { out.append(u); buffer.removeAll() }
        if buffer.count > 1_000_000 { buffer.removeAll() }          // never grow without bound on garbage
        return out
    }

    private static func parse(_ d: Data) -> [StatusUpdate] {
        if let u = parseOne(d) { return [u] }
        // fall back to line-by-line
        return String(decoding: d, as: UTF8.self).split(whereSeparator: \.isNewline).compactMap { parseOne(Data($0.utf8)) }
    }

    private static func parseOne(_ d: Data) -> StatusUpdate? {
        guard let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let url = obj["url"] as? String else { return nil }
        return StatusUpdate(url: url, data: obj["data"] as? [String: Any], raw: String(decoding: d, as: UTF8.self))
    }
}
