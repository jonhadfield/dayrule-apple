import Foundation

/// Read-only calendar overlay row (web `domain/ics.CalendarEvent`, PLAN §8.3).
/// Not a to-do — shown on Today / Scheduled only; never written to the vault.
struct CalendarEvent: Equatable, Identifiable, Sendable {
    var uid: String
    var title: String
    /// Local calendar date the event starts on (`YYYY-MM-DD`).
    var date: LocalDate
    /// `"HH:mm"` when timed; `nil` for all-day events.
    var time: String?

    var id: String { uid }
}

enum CalendarEvents {
    static func onDate(_ events: [CalendarEvent], _ date: LocalDate) -> [CalendarEvent] {
        events.filter { $0.date == date }
    }

    static func afterDate(_ events: [CalendarEvent], _ from: LocalDate) -> [CalendarEvent] {
        events.filter { $0.date > from }
    }

    /// One scan → date buckets for Scheduled day sections.
    static func groupedByDate(_ events: [CalendarEvent]) -> [LocalDate: [CalendarEvent]] {
        Dictionary(grouping: events, by: \.date)
    }

    /// Map EventKit-shaped drafts into overlay rows (local date + optional time).
    static func map(
        _ drafts: [Draft],
        calendar: Calendar = When.calendar
    ) -> [CalendarEvent] {
        drafts.compactMap { draft -> CalendarEvent? in
            let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let date = When.toLocalDate(draft.start, calendar: calendar)
            let time: String?
            if draft.isAllDay {
                time = nil
            } else {
                let c = calendar.dateComponents([.hour, .minute], from: draft.start)
                time = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
            }
            return CalendarEvent(
                uid: draft.uid.isEmpty ? "anon-\(date)-\(title)" : draft.uid,
                title: title,
                date: date,
                time: time
            )
        }
        .sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            let t0 = $0.time ?? ""
            let t1 = $1.time ?? ""
            if t0 != t1 { return t0 < t1 }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    /// Testable stand-in for an `EKEvent` (no EventKit dependency in unit tests).
    struct Draft: Equatable, Sendable {
        var uid: String
        var title: String
        var start: Date
        var isAllDay: Bool
    }
}
