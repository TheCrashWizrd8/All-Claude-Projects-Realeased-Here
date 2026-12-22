import AudioToolbox
import CoreHaptics
import CoreMotion
import PencilKit
import SwiftUI

struct TapPage: View {
    @AppStorage("tapCount") private var tapCount = 0
    @State private var engine: CHHapticEngine?
    @State private var message = ""

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Text("\(tapCount)")
                .font(.system(size: 96, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .minimumScaleFactor(0.4)
                .lineLimit(1)
            Text(tapCount == 1 ? "tap" : "taps").foregroundStyle(.secondary)
            Spacer()
            Button { tap() } label: { Text("Tap me").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
            Button { UIImpactFeedbackGenerator(style: .medium).impactOccurred() } label: {
                Text("Light tap (needs System Haptics on)").frame(maxWidth: .infinity)
            }
            Button { heartbeat() } label: { Text("Heartbeat pattern").frame(maxWidth: .infinity) }
            Button("Reset count") { withAnimation { tapCount = 0 } }
                .buttonStyle(.borderless)
                .disabled(tapCount == 0)
            Text(message).font(.footnote).foregroundStyle(.secondary)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .padding()
    }

    private func tap() {
        // The basic system vibration works even with System Haptics off.
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        withAnimation { tapCount += 1 }
    }

    private func heartbeat() {
        do {
            let engine = try CHHapticEngine()
            self.engine = engine
            try engine.start()
            let beats = (0..<4).flatMap { beat in
                [(0.0, Float(1)), (0.16, Float(0.6))].map { offset, strength in
                    CHHapticEvent(eventType: .hapticTransient, parameters: [
                        .init(parameterID: .hapticIntensity, value: strength),
                        .init(parameterID: .hapticSharpness, value: 0.3),
                    ], relativeTime: Double(beat) * 0.8 + offset)
                }
            }
            try engine.makePlayer(with: CHHapticPattern(events: beats, parameters: [])).start(atTime: 0)
            message = "Playing the pattern"
        } catch {
            message = error.localizedDescription
        }
    }
}

/// A ball with simple physics, stepped once per screen frame.
@Observable
final class BallModel {
    var position = CGPoint(x: 160, y: 160)
    @ObservationIgnored var velocity = CGVector.zero
    @ObservationIgnored var size = CGSize.zero
    @ObservationIgnored var isHeld = false
    @ObservationIgnored private var lastTime: Date?
    static let radius: CGFloat = 36

    func step(to time: Date, push: CGVector = .zero, drag: Double = 0.6) {
        defer { lastTime = time }
        guard let lastTime, !isHeld, size.width > 0 else { return }
        let seconds = min(time.timeIntervalSince(lastTime), 1 / 20)
        let slow = exp(-drag * seconds)
        velocity.dx = (velocity.dx + push.dx * seconds) * slow
        velocity.dy = (velocity.dy + push.dy * seconds) * slow
        var next = CGPoint(x: position.x + velocity.dx * seconds, y: position.y + velocity.dy * seconds)
        let radius = Self.radius
        if next.x < radius || next.x > size.width - radius { velocity.dx *= -0.75 }
        if next.y < radius || next.y > size.height - radius { velocity.dy *= -0.75 }
        next.x = min(max(next.x, radius), max(size.width - radius, radius))
        next.y = min(max(next.y, radius), max(size.height - radius, radius))
        if next != position { position = next }
    }
}

private struct Ball: View {
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [.yellow, .orange, .pink], center: .init(x: 0.35, y: 0.3), startRadius: 2, endRadius: 60))
            .frame(width: BallModel.radius * 2, height: BallModel.radius * 2)
            .shadow(color: .orange.opacity(0.4), radius: 12)
    }
}

struct DragPage: View {
    @State private var ball = BallModel()

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation) { timeline in
                Ball()
                    .position(ball.position)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                ball.isHeld = true
                                ball.position = value.location
                            }
                            .onEnded { value in
                                ball.velocity = CGVector(dx: value.velocity.width, dy: value.velocity.height)
                                ball.isHeld = false
                            }
                    )
                    .onChange(of: timeline.date) { _, date in ball.step(to: date) }
            }
            .onChange(of: proxy.size, initial: true) { _, size in ball.size = size }
        }
        .background(.quaternary.opacity(0.4))
    }
}

struct TiltPage: View {
    @State private var ball = BallModel()
    @State private var motion = CMMotionManager()
    @State private var goal = CGPoint(x: 240, y: 90)
    @State private var score = 0

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation) { timeline in
                ZStack {
                    Circle().stroke(.green, lineWidth: 6).frame(width: 96, height: 96).position(goal)
                    Ball().position(ball.position)
                    Text("Score: \(score)").font(.headline).position(x: proxy.size.width / 2, y: 24)
                }
                .onChange(of: timeline.date) { _, date in step(date, proxy.size) }
            }
            .onChange(of: proxy.size, initial: true) { _, size in ball.size = size }
        }
        .background(.quaternary.opacity(0.4))
        .overlay {
            if !motion.isDeviceMotionAvailable {
                ContentUnavailableView("No motion sensors", systemImage: "gyroscope")
            }
        }
        .onAppear { motion.startDeviceMotionUpdates() }
        .onDisappear { motion.stopDeviceMotionUpdates() }
    }

    private func step(_ date: Date, _ size: CGSize) {
        let gravity = motion.deviceMotion?.gravity
        ball.step(to: date, push: CGVector(dx: (gravity?.x ?? 0) * 1800, dy: -(gravity?.y ?? 0) * 1800))
        if hypot(ball.position.x - goal.x, ball.position.y - goal.y) < 24 {
            score += 1
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            goal = CGPoint(
                x: .random(in: 60...max(size.width - 60, 61)),
                y: .random(in: 80...max(size.height - 60, 81))
            )
        }
    }
}

struct PinchPage: View {
    @State private var scale = 1.0
    @State private var angle = Angle.zero
    @GestureState private var liveScale = 1.0
    @GestureState private var liveAngle = Angle.zero

    var body: some View {
        RoundedRectangle(cornerRadius: 28)
            .fill(LinearGradient(colors: [.orange, .pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 200, height: 200)
            .overlay { Image(systemName: "hand.pinch").font(.system(size: 60)).foregroundStyle(.white) }
            .scaleEffect(scale * liveScale)
            .rotationEffect(angle + liveAngle)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                MagnifyGesture()
                    .updating($liveScale) { value, state, _ in state = value.magnification }
                    .onEnded { scale = min(max(scale * $0.magnification, 0.4), 3) }
                    .simultaneously(with: RotateGesture()
                        .updating($liveAngle) { value, state, _ in state = value.rotation }
                        .onEnded { angle += $0.rotation })
            )
            .onTapGesture(count: 2) {
                withAnimation(.spring) { scale = 1; angle = .zero }
            }
            .clipped()
    }
}

struct MultiTouchPage: View {
    var body: some View {
        TouchView().background(.quaternary.opacity(0.4))
    }

    private struct TouchView: UIViewRepresentable {
        func makeUIView(context: Context) -> TouchTracker { TouchTracker() }
        func updateUIView(_ view: TouchTracker, context: Context) {}
    }

    final class TouchTracker: UIView {
        private var circles: [UITouch: UIView] = [:]
        private let label = UILabel()
        private var most = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
            label.font = .preferredFont(forTextStyle: .headline)
            label.textAlignment = .center
            addSubview(label)
            updateLabel()
        }

        required init?(coder: NSCoder) { fatalError("Not used from a storyboard") }

        override func layoutSubviews() {
            label.frame = CGRect(x: 0, y: 12, width: bounds.width, height: 30)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            let colors: [UIColor] = [.systemOrange, .systemPink, .systemBlue, .systemGreen, .systemPurple]
            for touch in touches {
                let circle = UIView(frame: CGRect(x: 0, y: 0, width: 110, height: 110))
                circle.backgroundColor = colors[circles.count % colors.count].withAlphaComponent(0.7)
                circle.layer.cornerRadius = 55
                circle.isUserInteractionEnabled = false
                circle.center = touch.location(in: self)
                addSubview(circle)
                circles[touch] = circle
            }
            updateLabel()
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches { circles[touch]?.center = touch.location(in: self) }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { remove(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { remove(touches) }

        private func remove(_ touches: Set<UITouch>) {
            for touch in touches { circles.removeValue(forKey: touch)?.removeFromSuperview() }
            updateLabel()
        }

        private func updateLabel() {
            most = max(most, circles.count)
            label.text = "Fingers: \(circles.count)   Most: \(most)"
        }
    }
}

struct AnimationPage: View {
    @State private var field = ParticleField()

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                field.step(to: timeline.date, in: size)
                for dot in field.dots {
                    let rect = CGRect(x: dot.x - 3, y: dot.y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: rect), with: .color(Color(hue: dot.hue, saturation: 0.8, brightness: 1)))
                }
                context.draw(
                    Text("\(Int(field.framesPerSecond.rounded())) frames per second").font(.headline).foregroundStyle(.white),
                    at: CGPoint(x: size.width / 2, y: 24)
                )
            }
        }
        .background(.black)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { field.target = $0.location }
                .onEnded { _ in field.target = nil }
        )
    }

    final class ParticleField {
        struct Dot { var x, y, dx, dy, hue: Double }
        var dots: [Dot] = []
        var target: CGPoint?
        var framesPerSecond = 0.0
        private var last: Date?

        func step(to date: Date, in size: CGSize) {
            if dots.isEmpty {
                dots = (0..<500).map { index in
                    Dot(x: .random(in: 0...max(size.width, 1)), y: .random(in: 0...max(size.height, 1)),
                        dx: .random(in: -60...60), dy: .random(in: -60...60), hue: Double(index) / 500)
                }
            }
            defer { last = date }
            guard let last, date > last else { return }
            let elapsed = date.timeIntervalSince(last)
            framesPerSecond += (1 / elapsed - framesPerSecond) * 0.05
            let seconds = min(elapsed, 1 / 20)
            for index in dots.indices {
                if let target {
                    dots[index].dx += (target.x - dots[index].x) * 4 * seconds
                    dots[index].dy += (target.y - dots[index].y) * 4 * seconds
                }
                dots[index].x += dots[index].dx * seconds
                dots[index].y += dots[index].dy * seconds
                if dots[index].x < 0 || dots[index].x > size.width { dots[index].dx *= -1 }
                if dots[index].y < 0 || dots[index].y > size.height { dots[index].dy *= -1 }
                dots[index].x = min(max(dots[index].x, 0), size.width)
                dots[index].y = min(max(dots[index].y, 0), size.height)
            }
        }
    }
}

struct ReorderPage: View {
    @State private var items = ["Apple", "Banana", "Cherry", "Grape", "Mango", "Orange", "Peach"]

    var body: some View {
        List {
            ForEach(items, id: \.self) { Text($0) }
                .onDelete { items.remove(atOffsets: $0) }
                .onMove { items.move(fromOffsets: $0, toOffset: $1) }
        }
        .toolbar { EditButton() }
    }
}

struct DrawPage: View {
    var body: some View { Canvas().ignoresSafeArea(.keyboard) }

    private struct Canvas: UIViewRepresentable {
        func makeCoordinator() -> PKToolPicker { PKToolPicker() }

        func makeUIView(context: Context) -> PKCanvasView {
            let canvas = PKCanvasView()
            canvas.drawingPolicy = .anyInput
            context.coordinator.addObserver(canvas)
            context.coordinator.setVisible(true, forFirstResponder: canvas)
            DispatchQueue.main.async { canvas.becomeFirstResponder() }
            return canvas
        }

        func updateUIView(_ canvas: PKCanvasView, context: Context) {}
    }
}

struct RotationPage: View {
    var body: some View {
        GeometryReader { proxy in
            let isWide = proxy.size.width > proxy.size.height
            VStack(spacing: 12) {
                Image(systemName: isWide ? "iphone.gen3.landscape" : "iphone.gen3").font(.system(size: 80))
                Text(isWide ? "Sideways" : "Upright").font(.title2.bold())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
