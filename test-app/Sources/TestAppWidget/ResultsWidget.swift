import SwiftUI
import TestAppShared
import WidgetKit

/// Shows how many tests have passed. The app sends it new results.
struct ResultsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ResultsWidget", provider: ResultsProvider()) { entry in
            ResultsWidgetView(summary: entry.summary)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Test Results")
        .description("How many tests have passed.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct ResultsEntry: TimelineEntry {
    let date: Date
    let summary: TestSummary?
}

struct ResultsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ResultsEntry {
        ResultsEntry(date: .now, summary: TestSummary(passed: 24, failed: 1, total: 50))
    }

    func getSnapshot(in context: Context, completion: @escaping (ResultsEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : ResultsEntry(date: .now, summary: .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ResultsEntry>) -> Void) {
        completion(Timeline(entries: [ResultsEntry(date: .now, summary: .load())], policy: .never))
    }
}

struct ResultsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let summary: TestSummary?

    private var progress: Double {
        guard let summary, summary.total > 0 else { return 0 }
        return Double(summary.passed) / Double(summary.total)
    }

    var body: some View {
        if family == .accessoryCircular {
            Gauge(value: progress) {
                Image(systemName: "checkmark")
            } currentValueLabel: {
                Text("\(summary?.passed ?? 0)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(summary?.passed ?? 0)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("of \(summary?.total ?? 0) tests passed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                ProgressView(value: progress)
                    .tint(.green)
                if let failed = summary?.failed, failed > 0 {
                    Text("\(failed) failed")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
