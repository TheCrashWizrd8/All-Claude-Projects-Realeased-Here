import CNDI
import Foundation
import VistaRender

/// Sends frames as an NDI® source. NDI® is a registered trademark of Vizrt NDI AB (https://ndi.video/).
/// The NDI library ships inside Vista.app; if it's missing, Vista keeps running and says so.
final class NDIOutput: @unchecked Sendable {
    enum State: Equatable { case off, unavailable(String), sending(String) }

    private let queue = DispatchQueue(label: "vista.ndi", qos: .userInteractive)
    private var sender: UnsafeMutableRawPointer?
    private(set) var state: State = .off
    private(set) var connections = 0
    private var name = ""
    private var fps = 30
    private var sent = 0, lastCount = Date()
    private(set) var sendFPS: Double = 0

    static var libraryCandidates: [String] {
        var c: [String] = []
        if let fw = Bundle.main.privateFrameworksPath { c.append(fw + "/libndi.dylib") }
        c.append(Bundle.main.bundlePath + "/Contents/Frameworks/libndi.dylib")
        if let env = ProcessInfo.processInfo.environment["NDI_RUNTIME_DIR_V6"] { c.append(env + "/libndi.dylib") }
        c += ["/usr/local/lib/libndi.dylib", "/Library/NDI SDK for Apple/lib/macOS/libndi.dylib", "/Library/NDI SDK for Apple/lib/macOS/libndi_advanced.dylib"]
        return c
    }

    static func load() -> String? {
        var err = [CChar](repeating: 0, count: 512)
        let paths = libraryCandidates
        let ok = withArrayOfCStrings(paths) { ptrs in vista_ndi_load(ptrs, Int32(paths.count), &err, Int32(err.count)) }
        return ok == 1 ? nil : String(cString: err)
    }

    static var version: String { String(cString: vista_ndi_version()) }

    func configure(enabled: Bool, name: String, fps: Int) {
        queue.async { [self] in
            if sender != nil, (!enabled || name != self.name) {
                vista_ndi_destroy_sender(sender); sender = nil
            }
            self.fps = fps
            guard enabled else { state = .off; return }
            if let err = Self.load() {
                state = .unavailable("NDI library not found (\(err)). Reinstall Vista from the DMG.")
                return
            }
            if sender == nil {
                let s = name.withCString { vista_ndi_create_sender($0) }
                guard let s else { state = .unavailable("NDI couldn't start a source called “\(name)”."); return }
                sender = s
                self.name = name
            }
            state = .sending(name)
        }
    }

    /// Sends the frame and releases it. A frame holds one of the renderer's three slots until it's sent, so if a
    /// receiver is slow the renderer drops new frames instead of building a backlog: the output never falls behind.
    func send(_ frame: Frame) {
        queue.async { [self] in
            defer { frame.release() }
            guard let sender else { return }
            vista_ndi_send(sender, frame.bytes.assumingMemoryBound(to: UInt8.self), Int32(frame.width), Int32(frame.height),
                           Int32(frame.bytesPerRow), Int32(fps * 1000), 1000)
            sent += 1
            let now = Date()
            if now.timeIntervalSince(lastCount) >= 1 {
                sendFPS = Double(sent) / now.timeIntervalSince(lastCount)
                sent = 0; lastCount = now
                connections = Int(vista_ndi_connections(sender))
            }
        }
    }

    var isSending: Bool { if case .sending = state { return true } else { return false } }
}

private func withArrayOfCStrings<R>(_ strings: [String], _ body: (UnsafePointer<UnsafePointer<CChar>?>) -> R) -> R {
    let dup = strings.map { strdup($0) }
    defer { dup.forEach { free($0) } }
    let ptrs: [UnsafePointer<CChar>?] = dup.map { $0.map { UnsafePointer<CChar>($0) } }
    return ptrs.withUnsafeBufferPointer { body($0.baseAddress!) }
}
