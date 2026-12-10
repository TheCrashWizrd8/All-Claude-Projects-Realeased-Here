import AppKit
import AVFoundation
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

    func start(lang: String) {
        stop()
        locale = lang
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else { self.onText?("(Speech recognition not allowed — enable it in System Settings › Privacy & Security)", false); return }
                self.active = true
                self.recognizer = SFSpeechRecognizer(locale: Locale(identifier: self.locale)) ?? SFSpeechRecognizer()
                let input = self.engine.inputNode
                let format = input.outputFormat(forBus: 0)
                input.removeTap(onBus: 0)
                input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buf, _ in self?.request?.append(buf) }
                self.engine.prepare()
                do { try self.engine.start() } catch { self.onText?("(Could not start the microphone for captions)", false); return }
                self.newTask()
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
        appMenu.addItem(withTitle: "Quit Voice Studio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu; menu.addItem(appItem)
        NSApp.mainMenu = menu

        captions.onText = { [weak self] text, final in
            let data = (try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed])) ?? Data("\"\"".utf8)
            let js = "window.nativeCaption && window.nativeCaption(\(String(decoding: data, as: UTF8.self)), \(final))"
            self?.web.evaluateJavaScript(js, completionHandler: nil)
        }

        // localhost origin so the page counts as a secure context (needed for the microphone API).
        if let url = Bundle.main.url(forResource: "index", withExtension: "html"),
           let html = try? String(contentsOf: url, encoding: .utf8) {
            web.loadHTMLString(html, baseURL: URL(string: "http://localhost/"))
        } else {
            web.loadHTMLString("<h3>index.html is missing from the app bundle</h3>", baseURL: nil)
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let body = m.body as? [String: Any], body["cmd"] as? String == "captions" else { return }
        if body["on"] as? Bool == true { captions.start(lang: body["lang"] as? String ?? "en-US") } else { captions.stop() }
    }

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
