import ActivityKit
import SwiftUI
import TestAppShared
import WidgetKit

/// A countdown plus the tap count, for the Lock Screen and the Dynamic Island.
struct TestLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TestActivityAttributes.self) { context in
            VStack(spacing: 12) {
                HStack {
                    Label("Test App", systemImage: "hand.tap.fill")
                        .font(.headline)
                    Spacer()
                    Text("\(context.state.taps) taps")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                ProgressView(
                    timerInterval: context.attributes.startDate...context.attributes.endDate,
                    countsDown: true
                )
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Test App", systemImage: "hand.tap.fill")
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.taps) taps")
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(
                        timerInterval: context.attributes.startDate...context.attributes.endDate,
                        countsDown: true
                    )
                }
            } compactLeading: {
                Image(systemName: "hand.tap.fill")
            } compactTrailing: {
                Text("\(context.state.taps)")
                    .monospacedDigit()
            } minimal: {
                Text("\(context.state.taps)")
                    .monospacedDigit()
            }
        }
    }
}
