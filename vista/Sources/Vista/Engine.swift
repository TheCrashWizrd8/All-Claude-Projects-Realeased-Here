import AppKit
import Combine
import Foundation
import Metal
import QuartzCore
import UniformTypeIdentifiers
import VistaCore
import VistaRender

/// Runs Vista: the frame clock (its own high-priority thread), audio, rendering, NDI, remote control and the show file.
/// The UI reads a published snapshot about 15 times a second; it never blocks the output.
@MainActor
final class Engine: ObservableObject {
    // MARK: Published for the UI
    @Published private(set) var show: Show
    @Published private(set) var target: Look
    @Published private(set) var position = -1
    @Published private(set) var blackout = false
    @Published private(set) var frozen = false
    @Published private(set) var transitioning = false
    @Published private(set) var progress: Float = 1
    @Published private(set) var log: [String] = []
    @Published private(set) var audioStatus: [String: AudioHub.Status] = [:]
    @Published private(set) var ndiState: NDIOutput.State = .off
    @Published private(set) var ndiConnections = 0
    @Published private(set) var renderError: String?
    @Published private(set) var thumbnails: [String: NSImage] = [:]
    @Published var transitionSeconds: Double = 4
    @Published private(set) var showURL: URL?
    @Published private(set) var dirty = false
    @Published var learnMIDI: String?          // binding id waiting for a MIDI message
    @Published private(set) var lastMIDI = ""

    /// Fast-changing values (meters, fps) live in their own object so only the meters redraw 15×/s, not the whole window.
    let meters = Meters()

    // MARK: Machinery
    let core: Locked<VistaState>
    let audioHub = AudioHub()
    let ndi = NDIOutput()
    private(set) var renderer: Renderer?
    let latest = Locked<Frame?>(nil)
    private var frameTimer: DispatchSourceTimer?
    private let frameQueue = DispatchQueue(label: "vista.frames", qos: .userInteractive)
    private var uiTimer: Timer?
    private var autosaveWork: DispatchWorkItem?
    private var frameCount = Locked(0)
    private var lastFPSCheck = CACurrentMediaTime()
    private(set) var remote: RemoteControl?

    static var supportFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Vista")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }
    static var autosaveURL: URL { supportFolder.appendingPathComponent("Current show.vista") }

    init(startRunning: Bool = true) {
        var s = Show()
        var url: URL?
        if let data = try? Data(contentsOf: Self.autosaveURL), let loaded = try? Show.decode(data) {
            s = loaded
            if let p = UserDefaults.standard.string(forKey: "showPath") { url = URL(fileURLWithPath: p) }
        }
        let state = VistaState(show: s)
        show = s
        showURL = url
        core = Locked(state)
        target = state.target
        transitionSeconds = s.defaultTransition
        do { renderer = try Renderer(width: s.output.width, height: s.output.height) }
        catch { renderError = error.localizedDescription }
        if startRunning { start() }
    }

    func start() {
        requestMicIfNeeded(show.sources)
        audioHub.apply(show.sources)
        ndi.configure(enabled: show.output.ndiEnabled, name: show.output.ndiName, fps: show.output.fps)
        startFrameClock()
        remote = RemoteControl(engine: self)
        remote?.apply(show.control)
        uiTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        makeThumbnails()
    }

    // MARK: Frame clock

    private func startFrameClock() {
        frameTimer?.cancel()
        guard let renderer else { return }
        let fps = max(1, show.output.fps)
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: frameQueue)
        t.schedule(deadline: .now(), repeating: .nanoseconds(1_000_000_000 / fps), leeway: .microseconds(500))
        let core = self.core, hub = audioHub, ndi = self.ndi, latest = self.latest, count = frameCount
        t.setEventHandler {
            let now = CACurrentMediaTime()
            let plan = core.with { $0.frame(at: now, audio: hub.features()) }
            renderer.render(plan) { frame in
                guard let frame else { return }
                count.with { $0 += 1 }
                latest.with { $0 = frame }
                if ndi.isSending { ndi.send(frame) } else { frame.release() }
            }
        }
        t.resume()
        frameTimer = t
    }

    /// Pulls state for the UI.
    private func refresh() {
        let (t, pos, bo, fr, tr, pr, lg, mo) = core.with { s in
            (s.target, s.show.cueList.position, s.blackout, s.frozen, s.transitioning, s.transitionProgress, s.log, s.modulator.outputs)
        }
        if t != target { target = t }
        if pos != position { position = pos }
        if bo != blackout { blackout = bo }
        if fr != frozen { frozen = fr }
        if tr != transitioning { transitioning = tr }
        if abs(pr - progress) > 0.005 || (pr == 1) != (progress == 1) { progress = pr }
        if lg != log { log = lg }
        meters.audio = audioHub.features()
        meters.mod = mo
        var st: [String: AudioHub.Status] = [:]
        for s in show.sources { st[s.id] = s.enabled ? audioHub.status(s.id) : .off }
        if st != audioStatus { audioStatus = st }
        if ndi.state != ndiState { ndiState = ndi.state }
        if ndi.connections != ndiConnections { ndiConnections = ndi.connections }
        let now = CACurrentMediaTime()
        if now - lastFPSCheck >= 1 {
            let n = frameCount.with { c -> Int in let v = c; c = 0; return v }
            meters.fps = Double(n) / (now - lastFPSCheck)
            lastFPSCheck = now
        }
        // Keep the show in step with things the state changed itself (cue position, reactivity, remote edits).
        let coreShow = core.with { $0.show }
        if coreShow != show { show = coreShow; scheduleAutosave() }
    }

    // MARK: Operator actions (any thread can call perform via `core`; the UI uses these)

    func perform(_ c: ControlCommand) {
        core.with { _ = $0.perform(c) }
        refresh()
    }
    func go() { perform(.go) }
    func back() { perform(.back) }
    func take(_ p: Preset, seconds: Double? = nil) {
        core.with { $0.take(p, seconds: seconds ?? transitionSeconds) }
        refresh()
    }
    func set(_ p: ParamID, _ v: Float) { core.with { $0.set(p, v) }; target = core.with { $0.target } }
    func setTransition(_ s: Double) { transitionSeconds = s; perform(.transition(s)) }

    // MARK: Show editing

    private func edit(_ f: (inout Show) -> Void) {
        core.with { s in f(&s.show) }
        show = core.with { $0.show }
        scheduleAutosave()
    }

    func updateCue(_ cue: Cue) { edit { s in if let i = s.cueList.cues.firstIndex(where: { $0.id == cue.id }) { s.cueList.cues[i] = cue } } }
    func addCue(_ cue: Cue) { edit { $0.cueList.cues.append(cue) } }
    func addCueFromScreen() {
        let n = show.cueList.cues.count + 1
        core.with { $0.addCueFromCurrent(name: "Cue \(n)", seconds: transitionSeconds) }
        show = core.with { $0.show }; scheduleAutosave(); makeThumbnails()
    }
    func addSeasonCue(_ season: Float) {
        addCue(Cue(name: ParamFormat.season(season), changes: [.season: season], seconds: 20))
    }
    func deleteCue(_ id: String) { edit { s in if let i = s.cueList.cues.firstIndex(where: { $0.id == id }) { s.cueList.remove(at: i) } } }
    func moveCues(from: IndexSet, to: Int) { edit { s in if let f = from.first { s.cueList.move(from: f, to: to) } } }
    func jump(to index: Int) { perform(.cue(index + 1)) }
    func resetCues() { perform(.reset) }

    func savePreset(name: String) {
        let clean = name.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        core.with { _ = $0.saveCurrentAsPreset(name: clean) }
        show = core.with { $0.show }; scheduleAutosave(); makeThumbnails()
    }
    func deletePreset(_ id: String) { edit { $0.customPresets.removeAll { $0.id == id } } }

    func setRoutes(_ r: [ModRoute]) { core.with { $0.setRoutes(r) }; show = core.with { $0.show }; scheduleAutosave() }
    func setReactivity(_ v: Float) { perform(.reactivity(v)) }

    /// Only ask for microphone access once a real audio input is in use (the demo beat and ProPresenter tap don't need it).
    private func requestMicIfNeeded(_ list: [AudioSourceConfig]) {
        if list.contains(where: { $0.enabled && $0.kind == .device }) { AudioHub.requestMicrophoneAccess() }
    }

    func setSources(_ list: [AudioSourceConfig]) {
        requestMicIfNeeded(list)
        edit { $0.sources = list }
        audioHub.apply(list)
    }
    func setOutput(_ o: OutputSettings) {
        let restartClock = o.fps != show.output.fps
        edit { $0.output = o }
        ndi.configure(enabled: o.ndiEnabled, name: o.ndiName.isEmpty ? "Vista" : o.ndiName, fps: o.fps)
        if restartClock { startFrameClock() }
    }
    func setControl(_ c: ControlSettings) { edit { $0.control = c }; remote?.apply(c) }
    func renameShow(_ n: String) { edit { $0.name = n } }

    // MARK: Files

    private func scheduleAutosave() {
        dirty = true
        autosaveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.autosave() } }
        autosaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }
    func autosave() {
        let s = core.with { $0.show }
        if let data = try? s.encoded() { try? data.write(to: Self.autosaveURL, options: .atomic) }
    }

    func newShow() {
        load(Show(), url: nil)
    }
    func load(_ s: Show, url: URL?) {
        core.with { st in st = VistaState(show: s) }
        show = s; showURL = url; transitionSeconds = s.defaultTransition
        UserDefaults.standard.set(url?.path, forKey: "showPath")
        requestMicIfNeeded(s.sources)
        audioHub.apply(s.sources)
        ndi.configure(enabled: s.output.ndiEnabled, name: s.output.ndiName, fps: s.output.fps)
        remote?.apply(s.control)
        autosave(); dirty = false; refresh(); makeThumbnails()
    }
    func open(_ url: URL) throws {
        let s = try Show.decode(try Data(contentsOf: url))
        load(s, url: url)
    }
    func save(to url: URL) throws {
        try core.with { $0.show }.encoded().write(to: url, options: .atomic)
        showURL = url; dirty = false
        UserDefaults.standard.set(url.path, forKey: "showPath")
    }

    // MARK: Thumbnails

    func makeThumbnails() {
        let presets = show.presets.filter { thumbnails[$0.id] == nil }
        guard !presets.isEmpty else { return }
        let weakSelf = WeakEngine(self)
        Task.detached(priority: .utility) {
            guard let small = try? Renderer(width: 384, height: 216) else { return }
            for p in presets {
                let plan = FramePlan(layers: [RenderLayer(engine: p.engine, params: p.params, opacity: 1, time: 12, seed: 17)], master: 1, audio: [:])
                guard let f = small.renderNow(plan) else { continue }
                let img = FrameImage.cgImage(f).map { NSImage(cgImage: $0, size: NSSize(width: 192, height: 108)) }
                f.release()
                if let img { await MainActor.run { weakSelf.engine?.thumbnails[p.id] = img } }
            }
        }
    }

    /// The latest frame as a JPEG (web panel preview).
    nonisolated func previewJPEG(scale: Int = 4) -> Data? {
        guard let f = latest.get, let img = FrameImage.cgImage(bytes: f.bytes, width: f.width, height: f.height, bytesPerRow: f.bytesPerRow, scale: scale) else { return nil }
        return FrameImage.encode(img, type: .jpeg, quality: 0.7)
    }

    func noteMIDI(_ s: String) { lastMIDI = s }

    func shutdown() {
        autosave()
        frameTimer?.cancel()
        ndi.configure(enabled: false, name: "", fps: 30)
        audioHub.apply([])
    }
}

/// Meters and frame rate, published separately from the show so they can refresh often without redrawing everything.
@MainActor
final class Meters: ObservableObject {
    @Published var audio: [String: AudioFeatures] = [:]
    @Published var mod: [String: Float] = [:]
    @Published var fps: Double = 0
}

/// Lets background work refer to the engine without keeping it alive.
final class WeakEngine: @unchecked Sendable {
    weak var engine: Engine?
    init(_ e: Engine?) { engine = e }
    static func optional(_ e: Engine?) -> WeakEngine { WeakEngine(e) }
}
