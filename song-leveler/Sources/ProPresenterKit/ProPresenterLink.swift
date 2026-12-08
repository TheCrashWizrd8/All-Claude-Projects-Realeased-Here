import Foundation

/// Read-only link to ProPresenter's network API (7.9+). Subscribes to the layers' "currently playing" streams and
/// reports cue starts. It never sends anything that changes ProPresenter, and any failure here only means the app
/// falls back to the live leveler: audio is never touched by this class.
public final class ProPresenterLink {
    public enum State: Equatable { case stopped, connecting, connected, failed(String) }

    public let host: String, port: Int
    public var onCue: ((CueEvent) -> Void)?
    public var onState: ((State) -> Void)?
    public var onRaw: ((String) -> Void)?                  // every raw update, for diagnostics

    private var task: Task<Void, Never>?
    private var tracker = CueTracker()
    public static let endpoints = ["transport/audio/current", "transport/presentation/current", "transport/announcement/current"]

    public init(host: String, port: Int) { self.host = host; self.port = port }

    public func start() {
        stop()
        task = Task { [weak self] in await self?.run() }
    }

    public func stop() { task?.cancel(); task = nil; onState?(.stopped) }

    /// `GET /v1/version`: a quick "is the API on, and what version is it" check.
    public static func fetchVersion(host: String, port: Int) async -> String? {
        guard let url = URL(string: "http://\(host):\(port)/v1/version") else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 4
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        if let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let name = o["name"] as? String ?? "ProPresenter"
            let ver = [o["major_version"], o["minor_version"], o["patch_version"]].compactMap { $0 as? Int }.map(String.init).joined(separator: ".")
            return ver.isEmpty ? name : "\(name) \(ver)"
        }
        return String(decoding: data.prefix(80), as: UTF8.self)
    }

    private func run() async {
        while !Task.isCancelled {
            onState?(.connecting)
            do {
                guard let url = URL(string: "http://\(host):\(port)/v1/status/updates") else { throw URLError(.badURL) }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.httpBody = try JSONSerialization.data(withJSONObject: Self.endpoints)
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                // A quiet stream is normal (nothing changes between songs) and macOS may not hand back the response until
                // data arrives, so no short request timeout here. Liveness is judged by the /v1/version check below.
                let cfg = URLSessionConfiguration.ephemeral
                cfg.timeoutIntervalForRequest = 24 * 3600; cfg.timeoutIntervalForResource = 24 * 3600
                let session = URLSession(configuration: cfg)
                let health = Task { [weak self, host, port] in
                    var misses = 0, announced = false
                    while !Task.isCancelled {
                        if await Self.fetchVersion(host: host, port: port) != nil {
                            misses = 0
                            if !announced { announced = true; self?.onState?(.connected) }
                        } else {
                            misses += 1
                            if misses >= 2 { session.invalidateAndCancel(); return }          // dead: drop the stream and reconnect
                        }
                        try? await Task.sleep(nanoseconds: announced ? 5_000_000_000 : 1_000_000_000)
                    }
                }
                defer { health.cancel(); session.invalidateAndCancel() }
                let (bytes, resp) = try await session.bytes(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    throw NSError(domain: "ProPresenterLink", code: code, userInfo: [NSLocalizedDescriptionKey: "ProPresenter answered \(code). Is the network API enabled?"])
                }
                var parser = StatusStreamParser()
                var chunk = Data()
                for try await b in bytes {
                    chunk.append(b)
                    if b == 0x0A || chunk.count >= 4096 {
                        for u in parser.feed(chunk) { handle(u) }
                        chunk.removeAll(keepingCapacity: true)
                    }
                }
                if !chunk.isEmpty { for u in parser.feed(chunk) { handle(u) } }
                throw URLError(.networkConnectionLost)
            } catch {
                if Task.isCancelled { break }
                onState?(.failed(error.localizedDescription))
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)                      // retry every 2 s, forever, quietly
        }
    }

    private func handle(_ u: StatusUpdate) {
        onRaw?(u.raw)
        if let cue = tracker.handle(u) { onCue?(cue) }
    }
}
