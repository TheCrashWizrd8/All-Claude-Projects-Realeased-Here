import Foundation

/// A school year defined by dates, e.g. "Year 12" from 5 Oct 2026 to 24 Dec 2027.
struct SchoolPeriod: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var start: Date
    var end: Date

    /// Inclusive of both the start and end days.
    func contains(_ date: Date) -> Bool {
        let cal = Calendar.current
        let from = cal.startOfDay(for: start)
        let to = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: end)) ?? end
        return date >= from && date < to
    }
}

enum SchoolYears {
    /// The school year a date falls in; dates outside every range use their calendar year.
    static func name(for date: Date, in periods: [SchoolPeriod]) -> String {
        if let period = periods.first(where: { $0.contains(date) }) {
            return FileSorter.folderName(period.name, fallback: "School Year")
        }
        return String(Calendar.current.component(.year, from: date))
    }

    static func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d)) ?? Date()
    }

    /// Starting point: Year 12 began this term (Term 4 2026) and runs to Christmas 2027.
    static let defaultPeriods = [
        SchoolPeriod(name: "Year 12", start: date(2026, 10, 5), end: date(2027, 12, 24)),
        SchoolPeriod(name: "Year 11", start: date(2025, 12, 25), end: date(2026, 10, 4)),
    ]
}
