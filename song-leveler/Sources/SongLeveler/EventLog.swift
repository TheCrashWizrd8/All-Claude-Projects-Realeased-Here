import Foundation

/// Support log (device changes, dropouts, bypass, new songs, gain). Written from a background queue only.
final class EventLog {
    static let shared = EventLog()
    private let q = DispatchQueue(label: "songleveler.log", qos: .utility)
    let url: URL
    private let df = ISO8601DateFormatter()

    private init() {
        let d = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SongLeveler")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        url = d.appendingPathComponent("app.log")
    }

    func log(_ s: String) {
        let line = "\(df.string(from: Date())) \(s)\n"
        q.async { [url] in
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path), (attrs[.size] as? Int ?? 0) > 5_000_000 {
                try? FileManager.default.removeItem(at: url.appendingPathExtension("1")); try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("1"))
            }
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
            else { try? line.write(to: url, atomically: true, encoding: .utf8) }
        }
    }
}
