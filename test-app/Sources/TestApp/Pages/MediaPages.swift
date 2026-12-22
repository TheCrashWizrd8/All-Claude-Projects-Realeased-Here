import ARKit
import AVKit
import Photos
import PhotosUI
import RealityKit
import Speech
import SwiftUI
import VisionKit

/// Apple's own player, which brings full screen, AirPlay and picture in picture.
private struct PlayerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
}

private struct PlayerPage: View {
    @State var player: AVPlayer
    @State private var rate: Float = 1

    var body: some View {
        VStack(spacing: 20) {
            PlayerView(player: player)
                .aspectRatio(16 / 9, contentMode: .fit)
            Picker("Speed", selection: $rate) {
                Text("0.5×").tag(Float(0.5))
                Text("1×").tag(Float(1))
                Text("2×").tag(Float(2))
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            Button("Start from the beginning", systemImage: "backward.end") {
                player.seek(to: .zero)
                player.playImmediately(atRate: rate)
            }
            .buttonStyle(.bordered)
            Spacer()
        }
        .onChange(of: rate) { _, rate in
            player.defaultRate = rate
            if player.rate != 0 { player.rate = rate }
        }
        .onAppear {
            // Plays even when the iPhone is on silent.
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
        }
    }
}

struct VideoPage: View {
    var body: some View {
        if let url = Bundle.main.url(forResource: "TestVideo", withExtension: "mp4") {
            PlayerPage(player: AVPlayer(url: url))
        } else {
            ContentUnavailableView("The test video is missing", systemImage: "film")
        }
    }
}

struct StreamPage: View {
    private let url = URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8")!
    var body: some View { PlayerPage(player: AVPlayer(url: url)) }
}

struct SpeakPage: View {
    @State private var text = "Hello! Test App can talk."
    @State private var speed = 0.5
    @State private var speaker = AVSpeechSynthesizer()

    var body: some View {
        Form {
            TextField("Something to say", text: $text, axis: .vertical)
            LabeledContent("Speed") { Slider(value: $speed, in: 0.3...0.65) }
            Button("Read it aloud", systemImage: "speaker.wave.2") {
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                speaker.stopSpeaking(at: .immediate)
                let words = AVSpeechUtterance(string: text)
                words.rate = Float(speed)
                speaker.speak(words)
            }
            .disabled(text.isEmpty)
        }
        .onDisappear { speaker.stopSpeaking(at: .immediate) }
    }
}

struct RecordPage: View {
    @State private var recorder: AVAudioRecorder?
    @State private var player: AVAudioPlayer?
    @State private var level = 0.0
    @State private var message = ""
    @State private var hasRecording = false
    private let url = URL.temporaryDirectory.appending(path: "recording.m4a")

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "mic.fill")
                .font(.system(size: 60))
                .foregroundStyle(recorder == nil ? .secondary : Color.red)
                .scaleEffect(1 + level)
                .animation(.easeOut(duration: 0.1), value: level)
            Text(message).foregroundStyle(.secondary)
            Spacer()
            Button(recorder == nil ? "Record" : "Stop") {
                if recorder == nil { Task { await start() } } else { stop() }
            }
            .buttonStyle(.borderedProminent)
            Button("Play it back") { play() }
                .buttonStyle(.bordered)
                .disabled(!hasRecording || recorder != nil)
        }
        .controlSize(.large)
        .padding()
        .task(id: recorder != nil) {
            while let recorder, !Task.isCancelled {
                recorder.updateMeters()
                level = pow(10, Double(recorder.averagePower(forChannel: 0)) / 30)
                try? await Task.sleep(for: .milliseconds(60))
            }
            level = 0
        }
        .onDisappear {
            stop()
            player?.stop()
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func start() async {
        guard await AVAudioApplication.requestRecordPermission() else {
            message = "The microphone is off for this app. Turn it on in Settings."
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, options: .defaultToSpeaker)
            try AVAudioSession.sharedInstance().setActive(true)
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
            ])
            recorder.isMeteringEnabled = true
            recorder.record()
            self.recorder = recorder
            message = "Recording…"
        } catch {
            message = error.localizedDescription
        }
    }

    private func stop() {
        guard let recorder else { return }
        message = "Recorded \(recorder.currentTime.formatted(.number.precision(.fractionLength(1)))) seconds"
        recorder.stop()
        self.recorder = nil
        hasRecording = true
    }

    private func play() {
        do {
            player = try AVAudioPlayer(contentsOf: url)
            player?.play()
        } catch {
            message = error.localizedDescription
        }
    }
}

@MainActor
@Observable
final class Dictation {
    private(set) var text = ""
    private(set) var message = ""
    private(set) var isRunning = false
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?

    func start() async {
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard status == .authorized, await AVAudioApplication.requestRecordPermission() else {
            message = "Speech or the microphone is off for this app. Turn them on in Settings."
            return
        }
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
            message = "Speech to text isn't available right now."
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement)
            try AVAudioSession.sharedInstance().setActive(true)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            let input = engine.inputNode
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()
            self.request = request
            text = ""
            message = recognizer.supportsOnDeviceRecognition ? "Listening on this iPhone only" : "Listening, using Apple's servers"
            isRunning = true
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let words = result?.bestTranscription.formattedString
                let isDone = error != nil || result?.isFinal == true
                Task { @MainActor in
                    if let words { self?.text = words }
                    if isDone { self?.stop() }
                }
            }
        } catch {
            message = error.localizedDescription
            stop()
        }
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
        task = nil
        if isRunning { message = "Stopped" }
        isRunning = false
    }
}

struct DictationPage: View {
    @State private var dictation = Dictation()

    var body: some View {
        VStack(spacing: 16) {
            ScrollView {
                Text(dictation.text.isEmpty ? "Your words appear here." : dictation.text)
                    .font(.title3)
                    .foregroundStyle(dictation.text.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(dictation.message).font(.footnote).foregroundStyle(.secondary)
            Button(dictation.isRunning ? "Stop" : "Start") {
                if dictation.isRunning { dictation.stop() } else { Task { await dictation.start() } }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding()
        .onDisappear { if dictation.isRunning { dictation.stop() } }
    }
}

struct CameraPage: View {
    @State private var photo: UIImage?
    @State private var isOpen = false

    var body: some View {
        VStack(spacing: 20) {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFit().clipShape(.rect(cornerRadius: 16))
            } else {
                ContentUnavailableView("No photo yet", systemImage: "camera")
            }
            Button("Open camera") { isOpen = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
        }
        .padding()
        .fullScreenCover(isPresented: $isOpen) {
            CameraView(photo: $photo).ignoresSafeArea()
        }
    }

    private struct CameraView: UIViewControllerRepresentable {
        @Binding var photo: UIImage?
        @Environment(\.dismiss) private var dismiss

        func makeCoordinator() -> Coordinator { Coordinator(self) }

        func makeUIViewController(context: Context) -> UIImagePickerController {
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

        final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
            let parent: CameraView
            init(_ parent: CameraView) { self.parent = parent }

            func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
                parent.photo = info[.originalImage] as? UIImage
                parent.dismiss()
            }

            func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
        }
    }
}

struct PhotosPage: View {
    @State private var choice: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var message = ""

    var body: some View {
        VStack(spacing: 16) {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFit().clipShape(.rect(cornerRadius: 16))
            } else {
                ContentUnavailableView("No photo picked", systemImage: "photo")
            }
            Text(message).font(.footnote).foregroundStyle(.secondary)
            PhotosPicker("Pick a photo", selection: $choice, matching: .images)
                .buttonStyle(.borderedProminent)
            Button("Save the test picture") { Task { await save() } }
                .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .padding()
        .onChange(of: choice) { _, choice in
            Task {
                guard let data = try? await choice?.loadTransferable(type: Data.self) else { return }
                photo = UIImage(data: data)
            }
        }
    }

    private func save() async {
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else {
            message = "Photos is off for this app. Turn it on in Settings."
            return
        }
        let picture = SamplePicture.make()
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: picture)
            }
            message = "Saved. Look for the orange picture in Photos."
        } catch {
            message = error.localizedDescription
        }
    }
}

enum SamplePicture {
    static func make() -> UIImage {
        let size = CGSize(width: 600, height: 400)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            NSString("Test App").draw(at: CGPoint(x: 110, y: 145), withAttributes: [
                .font: UIFont.systemFont(ofSize: 88, weight: .heavy), .foregroundColor: UIColor.white,
            ])
        }
    }
}

struct ScannerPage: View {
    @State private var found = "Nothing yet"

    var body: some View {
        if DataScannerViewController.isSupported {
            VStack(spacing: 0) {
                Scanner(found: $found)
                Text(found).lineLimit(3).padding()
            }
        } else {
            ContentUnavailableView("This iPhone can't scan", systemImage: "barcode.viewfinder")
        }
    }

    private struct Scanner: UIViewControllerRepresentable {
        @Binding var found: String

        func makeCoordinator() -> Coordinator { Coordinator(self) }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(
                recognizedDataTypes: [.text(), .barcode()],
                recognizesMultipleItems: true,
                isHighlightingEnabled: true
            )
            scanner.delegate = context.coordinator
            Task {
                if await AVCaptureDevice.requestAccess(for: .video) {
                    try? scanner.startScanning()
                } else {
                    found = "The camera is off for this app. Turn it on in Settings."
                }
            }
            return scanner
        }

        func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

        static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
            scanner.stopScanning()
        }

        @MainActor
        final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            let parent: Scanner
            init(_ parent: Scanner) { self.parent = parent }

            func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
                for item in items {
                    switch item {
                    case .text(let text): parent.found = text.transcript
                    case .barcode(let code): parent.found = "Code: \(code.payloadStringValue ?? "unreadable")"
                    @unknown default: break
                    }
                }
            }
        }
    }
}

struct ARPage: View {
    var body: some View {
        if ARWorldTrackingConfiguration.isSupported {
            CubeView()
                .overlay(alignment: .top) {
                    if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
                        Label("LiDAR found", systemImage: "checkmark")
                            .font(.footnote)
                            .padding(8)
                            .background(.regularMaterial, in: .capsule)
                            .padding()
                    }
                }
        } else {
            ContentUnavailableView("AR isn't available", systemImage: "arkit")
        }
    }

    private struct CubeView: UIViewRepresentable {
        func makeCoordinator() -> Coordinator { Coordinator() }

        func makeUIView(context: Context) -> ARView {
            let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
            let configuration = ARWorldTrackingConfiguration()
            configuration.planeDetection = [.horizontal]
            configuration.environmentTexturing = .automatic
            view.session.run(configuration)
            let coach = ARCoachingOverlayView(frame: view.bounds)
            coach.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            coach.session = view.session
            coach.goal = .horizontalPlane
            view.addSubview(coach)
            view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped)))
            return view
        }

        func updateUIView(_ view: ARView, context: Context) {}

        static func dismantleUIView(_ view: ARView, coordinator: Coordinator) { view.session.pause() }

        @MainActor
        final class Coordinator: NSObject {
            @objc func tapped(_ gesture: UITapGestureRecognizer) {
                guard let view = gesture.view as? ARView,
                      let hit = view.raycast(from: gesture.location(in: view), allowing: .estimatedPlane, alignment: .horizontal).first
                else { return }
                let colors: [UIColor] = [.systemOrange, .systemPink, .systemBlue, .systemGreen]
                let cube = ModelEntity(
                    mesh: .generateBox(size: 0.08, cornerRadius: 0.008),
                    materials: [SimpleMaterial(color: colors.randomElement()!, roughness: 0.3, isMetallic: true)]
                )
                cube.position.y = 0.04
                let anchor = AnchorEntity(world: hit.worldTransform)
                anchor.addChild(cube)
                view.scene.addAnchor(anchor)
            }
        }
    }
}

struct TorchPage: View {
    @State private var isOn = false
    @State private var brightness = 0.5
    @State private var message = ""

    var body: some View {
        Form {
            Toggle("Torch", isOn: $isOn)
            LabeledContent("Brightness") { Slider(value: $brightness, in: 0.1...1) }
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        }
        .onChange(of: isOn) { apply() }
        .onChange(of: brightness) { apply() }
        .onDisappear {
            isOn = false
            apply()
        }
    }

    private func apply() {
        guard let camera = AVCaptureDevice.default(for: .video), camera.hasTorch else {
            message = "This iPhone has no torch."
            return
        }
        do {
            try camera.lockForConfiguration()
            defer { camera.unlockForConfiguration() }
            if isOn { try camera.setTorchModeOn(level: Float(brightness)) } else { camera.torchMode = .off }
        } catch {
            message = error.localizedDescription
        }
    }
}
