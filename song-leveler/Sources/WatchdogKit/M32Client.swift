import Foundation
import Darwin

/// Minimal OSC-over-UDP client for the Midas M32 (port 10023).
public final class M32Client {
    public let host: String
    public let port: UInt16
    private var fd: Int32 = -1
    private let lock = NSLock()
    private var mute: [Int: Int32] = [:]          // channel -> last reported mix/on
    public private(set) var lastReply = Date.distantPast
    /// When false the client is read-only: it can query the desk but will never send a mute/unmute.
    public var writesEnabled = true
    private var meters: [Float] = []
    private var running = false

    public init(host: String, port: UInt16 = 10023) { self.host = host; self.port = port }

    public var linkUp: Bool { Date().timeIntervalSince(lastReply) < 3 }

    public func open() -> Bool {
        fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return false }
        var addr = sockaddr_in(); addr.sin_family = sa_family_t(AF_INET); addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return false }
        let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard ok == 0 else { return false }
        var tv = timeval(tv_sec: 0, tv_usec: 100_000); setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        running = true
        Thread.detachNewThread { [weak self] in self?.receiveLoop() }
        Thread.detachNewThread { [weak self] in self?.keepAliveLoop() }
        return true
    }

    public func close() { running = false; if fd >= 0 { Darwin.close(fd); fd = -1 } }

    private func send(_ bytes: [UInt8]) { if fd >= 0 { _ = Darwin.send(fd, bytes, bytes.count, 0) } }
    public func send(_ m: OSCMessage) { send(OSC.encode(m)) }

    private func receiveLoop() {
        var buf = [UInt8](repeating: 0, count: 2048)
        while running && fd >= 0 {
            let n = recv(fd, &buf, buf.count, 0)
            guard n > 0, let m = OSC.decode(Array(buf[0..<n])) else { continue }
            lock.lock(); lastReply = Date()
            if m.address.hasPrefix("/ch/"), m.address.hasSuffix("/mix/on"), case .int(let v)? = m.args.first,
               let ch = Int(m.address.dropFirst(4).prefix(2)) { mute[ch] = v }
            if m.address.hasPrefix("/meters"), case .blob(let b)? = m.args.first { meters = OSC.meterValues(fromBlob: b) }
            lock.unlock()
        }
    }

    /// Link check every second; meter subscription renewed every 5 s (the desk stops after 10 s).
    private func keepAliveLoop() {
        var tick = 0
        while running {
            send(OSCMessage("/info"))
            if tick % 5 == 0 { send(OSCMessage("/meters", [.string("/meters/1"), .int(0), .int(0), .int(1)])) }
            tick += 1; Thread.sleep(forTimeInterval: 1)
        }
    }

    /// Latest linear input level for channel `ch` (1-based) from the meter stream, or nil if none yet.
    public func inputLevel(channel ch: Int) -> Float? {
        lock.lock(); defer { lock.unlock() }
        return ch >= 1 && ch <= meters.count ? meters[ch - 1] : nil
    }

    /// Unmute `on`, mute `off` in one bundle, then read back and resend until the desk confirms.
    /// Blocking: call from a background queue. Returns true when confirmed.
    @discardableResult
    public func switchPairs(unmute on: [Int], mute off: [Int], attempts: Int = 20) -> Bool {
        func msgs(_ chs: [Int], _ v: Int32) -> [OSCMessage] { chs.map { OSCMessage(String(format: "/ch/%02d/mix/on", $0), [.int(v)]) } }
        let set = msgs(on, 1) + msgs(off, 0)
        for _ in 0..<attempts {
            guard writesEnabled else { return false }          // checked every attempt, so turning the switch OFF stops a resend loop
            send(OSC.bundle(set))
            for c in on + off { send(OSCMessage(String(format: "/ch/%02d/mix/on", c))) }
            Thread.sleep(forTimeInterval: 0.05)
            lock.lock(); let ok = on.allSatisfy { mute[$0] == 1 } && off.allSatisfy { mute[$0] == 0 }; lock.unlock()
            if ok { return true }
        }
        return false
    }
}
