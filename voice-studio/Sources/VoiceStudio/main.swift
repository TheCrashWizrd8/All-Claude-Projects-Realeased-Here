import AppKit
import AVFoundation
import CoreAudio
import Speech
import WebKit

/// Live captions through macOS speech recognition (WKWebView has no browser speech API).
final class Captions {
    var onText: ((String, Bool) -> Void)?
    private let engine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var active = false
    private var locale = "en-US"
    private var deviceName = ""

    func start(lang: String, device: String) {
        stop()
        locale = lang
        deviceName = device
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else { self.onText?("(Speech recognition not allowed — enable it in System Settings › Privacy & Security)", false); return }
                self.active = true
                self.recognizer = SFSpeechRecognizer(locale: Locale(identifier: self.locale)) ?? SFSpeechRecognizer()
                let input = self.engine.inputNode
                self.selectInputDevice(input)
                let format = input.outputFormat(forBus: 0)
                input.removeTap(onBus: 0)
                input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buf, _ in self?.request?.append(buf) }
                self.engine.prepare()
                do { try self.engine.start() } catch { self.onText?("(Could not start the microphone for captions)", false); return }
                self.newTask()
            }
        }
    }

    /// Makes captions listen to the same input the page chose (matched by name), not just the system default.
    private func selectInputDevice(_ input: AVAudioInputNode) {
        guard !deviceName.isEmpty, let unit = input.audioUnit else { return }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return }
        let want = deviceName.lowercased()
        for var id in ids {
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
            var sz: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &sz) == noErr, sz > 0 else { continue }
            var nameAddr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var cf: Unmanaged<CFString>?
            var nsz = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &nsz, &cf) == noErr, let name = cf?.takeRetainedValue() as String? else { continue }
            let n = name.lowercased()
            if n == want || want.contains(n) || n.contains(want) {
                AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
                return
            }
        }
    }

    func stop() {
        active = false
        task?.cancel(); task = nil
        request?.endAudio(); request = nil
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
    }

    /// Recognition requests time out after about a minute, so roll to a new one after every final result.
    private func newTask() {
        guard active, let recognizer = recognizer, recognizer.isAvailable else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        request = req
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self = self else { return }
            DispatchQueue.main.async {
                if let r = result { self.onText?(r.bestTranscription.formattedString, r.isFinal) }
                if error != nil || result?.isFinal == true {
                    self.task = nil
                    if self.active { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.newTask() } }
                }
            }
        }
    }
}

/// Wired headset mics plug into the built-in input, which exposes the jack as another "data source"
/// (e.g. "Headphone Microphone" / "External Microphone"). Select it so the app hears the jack mic.
enum JackMic {
    struct Result { var used: String?; var sources: [String] }

    static func apply() -> Result {
        var result = Result(used: nil, sources: [])
        for dev in allDevices() {
            var transport: UInt32 = 0
            var tsz = UInt32(MemoryLayout<UInt32>.size)
            var ta = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(dev, &ta, 0, nil, &tsz, &transport) == noErr, transport == kAudioDeviceTransportTypeBuiltIn else { continue }
            var da = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSources, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(dev, &da, 0, nil, &size) == noErr, size > 0 else { continue }
            var ids = [UInt32](repeating: 0, count: Int(size) / MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(dev, &da, 0, nil, &size, &ids) == noErr else { continue }
            for id in ids {
                let name = sourceName(dev, id)
                result.sources.append(name)
                if result.used == nil, name.range(of: "headphone|headset|external|line", options: [.regularExpression, .caseInsensitive]) != nil {
                    var chosen = id
                    var sa = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
                    if AudioObjectSetPropertyData(dev, &sa, 0, nil, UInt32(MemoryLayout<UInt32>.size), &chosen) == noErr {
                        result.used = name
                        var input = dev
                        var dd = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
                        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &dd, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &input)
                    }
                }
            }
        }
        return result
    }

    private static func allDevices() -> [AudioDeviceID] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func sourceName(_ dev: AudioDeviceID, _ source: UInt32) -> String {
        var src = source
        var name: Unmanaged<CFString>?
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSourceNameForIDCFString, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        return withUnsafeMutablePointer(to: &src) { sp -> String in
            withUnsafeMutablePointer(to: &name) { np -> String in
                var tr = AudioValueTranslation(mInputData: UnsafeMutableRawPointer(sp), mInputDataSize: UInt32(MemoryLayout<UInt32>.size),
                                               mOutputData: UnsafeMutableRawPointer(np), mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size))
                var sz = UInt32(MemoryLayout<AudioValueTranslation>.size)
                guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &sz, &tr) == noErr, let n = np.pointee?.takeRetainedValue() else { return "" }
                return n as String
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKUIDelegate, WKScriptMessageHandler {
    var window: NSWindow!
    var web: WKWebView!
    let captions = Captions()

    func applicationDidFinishLaunching(_ n: Notification) {
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(self, name: "native")
        cfg.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: .zero, configuration: cfg)
        web.uiDelegate = self

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1220, height: 840),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Voice Studio"
        window.contentView = web
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        let menu = NSMenu(), appItem = NSMenuItem(), appMenu = NSMenu()
        let upd = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        upd.target = self
        appMenu.addItem(upd)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Voice Studio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu; menu.addItem(appItem)
        NSApp.mainMenu = menu

        captions.onText = { [weak self] text, final in
            let data = (try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed])) ?? Data("\"\"".utf8)
            let js = "window.nativeCaption && window.nativeCaption(\(String(decoding: data, as: UTF8.self)), \(final))"
            self?.web.evaluateJavaScript(js, completionHandler: nil)
        }

        // Quietly look for a new version a few seconds after launch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { Task { @MainActor in await Updater.shared.check(silent: true) } }

        // localhost origin so the page counts as a secure context (needed for the microphone API).
        if let url = Bundle.main.url(forResource: "index", withExtension: "html"),
           let html = try? String(contentsOf: url, encoding: .utf8) {
            web.loadHTMLString(html, baseURL: URL(string: "http://localhost/"))
        } else {
            web.loadHTMLString("<h3>index.html is missing from the app bundle</h3>", baseURL: nil)
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let body = m.body as? [String: Any], let cmd = body["cmd"] as? String else { return }
        if cmd == "update" { checkForUpdates(); return }
        if cmd == "wired" {
            let r = JackMic.apply()
            let json: [String: Any] = ["used": r.used as Any? ?? NSNull(), "sources": r.sources.filter { !$0.isEmpty }]
            let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data("{\"used\":null,\"sources\":[]}".utf8)
            web.evaluateJavaScript("window.nativeWired && window.nativeWired(\(String(decoding: data, as: UTF8.self)))", completionHandler: nil)
            return
        }
        guard cmd == "captions" else { return }
        if body["on"] as? Bool == true {
            captions.start(lang: body["lang"] as? String ?? "en-US", device: body["device"] as? String ?? "")
        } else { captions.stop() }
    }

    @objc func checkForUpdates() { Task { @MainActor in await Updater.shared.check(silent: false) } }

    // The app has its own macOS microphone permission, so let the page use it.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.grant) }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { captions.stop() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
