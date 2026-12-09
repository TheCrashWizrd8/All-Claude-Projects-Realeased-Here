import AudioIO
import Foundation

/// The old command-line probes, built into the app: interface check, tone per output pair, and ProPresenter capture test.
@MainActor
final class DiagnosticsModel: ObservableObject {
    @Published var interfaceSummary = ""
    @Published var interfaceLines: [String] = []
    @Published var interfaceBusy = false
    @Published var toneStatus = ""
    @Published var toneBusy = false
    @Published var captureStatus = ""
    @Published var captureOK: Bool?
    @Published var captureBusy = false
    private var tester: ToneTester?
    private var toneTask: Task<Void, Never>?

    func checkInterface() {
        interfaceBusy = true; interfaceSummary = "Checking…"; interfaceLines = []
        Task {
            let r = await Task.detached { UsbInspector.focusrite(tryOpen: true) }.value
            interfaceSummary = r.found ? "Found: \(r.summary)" : r.summary
            interfaceLines = r.lines; interfaceBusy = false
        }
    }

    /// Plays one pair (or each pair in turn) for 5 s at a quiet level. Refuses nothing itself: the view only offers this while the leveler is stopped.
    func playTones(on device: AudioDeviceInfo, pairs: [Int]) {
        stopTones()
        toneBusy = true
        toneTask = Task {
            let t = ToneTester(); tester = t
            do { try t.start(device: device) } catch { toneStatus = error.localizedDescription; toneBusy = false; return }
            for p in pairs {
                if Task.isCancelled { break }
                t.play(pair: p)
                toneStatus = "Playing a quiet tone on outputs \(2 * p + 1)–\(2 * p + 2) (\(Int(ToneTester.frequency(forPair: p))) Hz). Watch which M32 channel moves."
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                t.silence()
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
            t.stop(); tester = nil; toneBusy = false
            toneStatus = Task.isCancelled ? "Stopped." : "Done. Did the right M32 channels move, and nothing else?"
        }
    }

    func stopTones() { toneTask?.cancel(); tester?.stop(); tester = nil; toneBusy = false }

    func testCapture(clockUID: String) {
        captureBusy = true; captureOK = nil; captureStatus = "Listening to ProPresenter for a few seconds…"
        Task {
            let r = await Task.detached { CaptureTest.run(clockDeviceUID: clockUID) }.value
            captureOK = r.ok; captureStatus = r.text; captureBusy = false
        }
    }
}
