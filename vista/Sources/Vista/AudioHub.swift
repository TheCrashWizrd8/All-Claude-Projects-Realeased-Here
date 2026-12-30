import AVFoundation
import Foundation
import os
import VistaCore

/// A small lock for data shared with audio and frame threads.
final class Locked<T>: @unchecked Sendable {
    private var value: T
    private var lock = os_unfair_lock()
    init(_ v: T) { value = v }
    func with<R>(_ f: (inout T) -> R) -> R {
        os_unfair_lock_lock(&lock); defer { os_unfair_lock_unlock(&lock) }
        return f(&value)
    }
    var get: T { with { $0 } }
}

/// Runs every enabled audio source: one capture and one analyzer each. Thread-safe.
final class AudioHub: @unchecked Sendable {
    enum Status: Equatable {
        case off, listening, waiting(String), failed(String)
        var text: String {
            switch self {
            case .off: "Off"
            case .listening: "Listening"
            case .waiting(let s): s
            case .failed(let s): s
            }
        }
        var ok: Bool { self == .listening }
    }

    private final class Running {
        var config: AudioSourceConfig
        var capture: AudioCapture?
        let analyzer: Locked<AudioAnalyzer>
        var status: Status = .off
        let started = Date()
        init(config: AudioSourceConfig, sampleRate: Double) {
            self.config = config
            var a = AudioAnalyzer(sampleRate: sampleRate)
            a.gainDB = config.gainDB; a.gateDB = config.gateDB; a.autoRange = config.autoRange; a.beatSensitivity = config.beatSensitivity
            analyzer = Locked(a)
        }
    }

    private let sources = Locked<[String: Running]>([:])
    private var configs: [AudioSourceConfig] = []
    private var watchdog: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "vista.audio-hub")

    init() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 2, repeating: 2)
        t.setEventHandler { [weak self] in self?.heal() }
        t.resume()
        watchdog = t
    }

    /// Latest features of every source, keyed by source id. Called by the frame clock.
    func features() -> [String: AudioFeatures] {
        let running = sources.with { $0 }
        var out: [String: AudioFeatures] = [:]
        for (id, r) in running { out[id] = r.analyzer.with { $0.features } }
        return out
    }

    func status(_ id: String) -> Status { sources.with { $0[id]?.status } ?? .off }

    /// Applies a new list of sources: starts new ones, stops removed ones, restarts changed ones.
    func apply(_ list: [AudioSourceConfig]) {
        queue.async { [self] in
            configs = list
            let wanted = Dictionary(uniqueKeysWithValues: list.filter(\.enabled).map { ($0.id, $0) })
            let current = sources.with { $0 }
            for (id, r) in current {
                guard let w = wanted[id] else { r.capture?.stop(); sources.with { $0[id] = nil }; continue }
                if Self.sameCapture(w, r.config) {
                    // Only analysis settings changed: update them live, no dropout.
                    r.config = w
                    r.analyzer.with { a in a.gainDB = w.gainDB; a.gateDB = w.gateDB; a.autoRange = w.autoRange; a.beatSensitivity = w.beatSensitivity }
                } else {
                    r.capture?.stop()
                    sources.with { $0[id] = nil }
                }
            }
            for (id, c) in wanted where sources.with({ $0[id] }) == nil { start(c) }
        }
    }

    static func sameCapture(_ a: AudioSourceConfig, _ b: AudioSourceConfig) -> Bool {
        a.kind == b.kind && a.deviceUID == b.deviceUID && a.channels == b.channels && a.enabled == b.enabled && a.demoBPM == b.demoBPM
    }

    private func start(_ c: AudioSourceConfig) {
        var rate = 48_000.0
        if c.kind == .device, let d = AudioDevices.device(uid: c.deviceUID) { rate = d.sampleRate }
        let r = Running(config: c, sampleRate: rate)
        let analyzer = r.analyzer
        let sink: (UnsafeBufferPointer<Float>) -> Void = { buf in analyzer.with { $0.process(buf) } }
        do {
            switch c.kind {
            case .demo:
                r.capture = DemoCapture(bpm: Double(c.demoBPM), sink: sink)
            case .device:
                guard !c.deviceUID.isEmpty else { throw CaptureError("Choose an input device.") }
                if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                    throw CaptureError("Waiting for permission to hear audio inputs. Click Allow when macOS asks.")
                }
                guard AVCaptureDevice.authorizationStatus(for: .audio) != .denied else {
                    throw CaptureError("Vista isn't allowed to hear audio inputs. Turn it on in System Settings → Privacy & Security → Microphone.")
                }
                r.capture = try DeviceCapture(uid: c.deviceUID, channels: c.channels, sink: sink)
            case .processTap:
                guard #available(macOS 14.2, *) else { throw CaptureError("Capturing another app's sound needs macOS 14.2 or later.") }
                r.capture = ProcessTapCapture(match: c.deviceUID.isEmpty ? "propresenter" : c.deviceUID, sink: sink)
            }
            try r.capture?.start()
            r.status = .listening
        } catch {
            r.capture = nil
            let msg = error.localizedDescription
            r.status = (msg.hasPrefix("Waiting") || msg.contains("isn't playing") || msg.contains("isn't connected")) ? .waiting(msg) : .failed(msg)
        }
        sources.with { $0[c.id] = r }
    }

    /// Every 2 s: retry sources that are waiting (ProPresenter not open, device unplugged) and rebuild taps after restarts.
    private func heal() {
        let current = sources.with { $0 }
        for (id, r) in current {
            var restart = false
            if r.capture == nil && r.config.enabled {
                if case .failed = r.status { restart = Date().timeIntervalSince(r.started) > 15 } else { restart = true }
            }
            if #available(macOS 14.2, *), let tap = r.capture as? ProcessTapCapture, tap.needsRestart() { restart = true }
            if let dev = r.capture as? DeviceCapture, AudioDevices.device(uid: dev.uid) == nil {
                dev.stop(); restart = true
            }
            if restart {
                r.capture?.stop()
                sources.with { $0[id] = nil }
                start(r.config)
            }
        }
    }

    static func requestMicrophoneAccess() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        }
    }
}
