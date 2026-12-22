import AudioToolbox
import SwiftUI
import UIKit

/// Checks the basics on a real device: touch, haptics, saved data, the notch
/// panel and the Live Activity.
struct ContentView: View {
    @AppStorage("tapCount") private var tapCount = 0
    @Environment(\.scenePhase) private var scenePhase
    @State private var liveActivity = LiveActivityController()
    @State private var notifications = NotificationTester.shared
    @State private var isNotchOpen = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                counter
                Spacer()
                buttons
                footer
            }
            .padding()
            .navigationTitle("Test App")
            .toolbar {
                Button("Reset") {
                    withAnimation { tapCount = 0 }
                }
                .disabled(tapCount == 0)
            }
        }
        .overlay {
            NotchPanel(isOpen: $isNotchOpen, taps: tapCount)
        }
        .statusBarHidden(isNotchOpen)
        .onChange(of: tapCount) { _, taps in
            Task { await liveActivity.update(taps: taps) }
        }
        .onOpenURL(perform: handle)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { liveActivity.refresh() }
        }
    }

    /// Lets Shortcuts add taps by opening testapp://tap or testapp://tap?count=5.
    private func handle(_ url: URL) {
        guard url.scheme == "testapp", url.host() == "tap" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        let count = items?.first { $0.name == "count" }?.value.flatMap(Int.init) ?? 1
        withAnimation { tapCount += min(max(count, 1), 100) }
    }

    /// Uses the basic system vibration because iOS drops UIKit's lighter
    /// haptics on the test iPhone.
    private func vibrate() {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }

    private var counter: some View {
        VStack(spacing: 8) {
            Text("\(tapCount)")
                .font(.system(size: 96, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .minimumScaleFactor(0.4)
                .lineLimit(1)
            Text(tapCount == 1 ? "tap" : "taps")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            Button {
                vibrate()
                withAnimation { tapCount += 1 }
            } label: {
                Text("Tap me")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                vibrate()
            } label: {
                Text("Test strong vibration")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button {
                Task { await notifications.sendTest(taps: tapCount) }
            } label: {
                Text("Notify me in 5 seconds")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button {
                if liveActivity.isRunning {
                    Task { await liveActivity.stop() }
                } else {
                    liveActivity.start(taps: tapCount)
                }
            } label: {
                Text(liveActivity.isRunning ? "Stop Live Activity" : "Start Live Activity")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button {
                isNotchOpen.toggle()
            } label: {
                Text(isNotchOpen ? "Close notch panel" : "Open notch panel")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
    }

    private var footer: some View {
        VStack(spacing: 4) {
            if let message = liveActivity.errorMessage {
                Text(message)
                    .foregroundStyle(.red)
            }
            if let status = notifications.status {
                Text(status)
                    .foregroundStyle(.secondary)
            }
            Text("Built with xtool · iOS \(UIDevice.current.systemVersion)")
                .foregroundStyle(.secondary)
        }
        .font(.footnote)
        .multilineTextAlignment(.center)
    }
}
