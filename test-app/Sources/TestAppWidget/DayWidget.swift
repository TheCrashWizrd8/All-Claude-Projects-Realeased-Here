import SwiftUI
import WidgetKit

/// Shows the date and how much of today has passed.
struct DayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayWidget", provider: DayProvider()) { entry in
            DayWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Day Progress")
        .description("Today's date and how much of the day has passed.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct DayEntry: TimelineEntry {
    let date: Date

    /// How much of the day has passed, from 0 to 1.
    var progress: Double {
        guard let day = Calendar.current.dateInterval(of: .day, for: date) else { return 0 }
        return date.timeIntervalSince(day.start) / day.duration
    }
}

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry {
        DayEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        completion(DayEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        // One entry every 15 minutes for six hours, then ask for more.
        let now = Date.now
        let entries = (0..<24).map { DayEntry(date: now.addingTimeInterval(Double($0) * 15 * 60)) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct DayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DayEntry

    private var percent: String {
        entry.progress.formatted(.percent.precision(.fractionLength(0)))
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: entry.progress) {
                Text("Day")
            } currentValueLabel: {
                Text(percent)
            }
            .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text(entry.date, format: .dateTime.weekday(.wide).day())
                    .font(.headline)
                ProgressView(value: entry.progress)
                Text("\(percent) of today")
                    .font(.caption)
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.date, format: .dateTime.weekday(.wide))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
                Text(entry.date, format: .dateTime.day().month(.abbreviated))
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Spacer()
                ProgressView(value: entry.progress)
                Text("\(percent) of today")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
