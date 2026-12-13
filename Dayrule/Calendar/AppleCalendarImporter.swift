import Foundation

#if os(iOS)
import EventKit

/// Reads Apple Calendar via EventKit for the Today / Scheduled overlay.
/// Titles stay in process memory only; nothing is sent to Dayrule’s servers.
enum AppleCalendarImporter {
    enum ImportError: Error, LocalizedError, Equatable {
        case accessDenied
        case noCalendars
        case noEvents

        var errorDescription: String? {
            switch self {
            case .accessDenied:
                "Calendar access was denied. Enable it in Settings → Dayrule → Calendars."
            case .noCalendars:
                "No calendars were found on this device."
            case .noEvents:
                "No upcoming events were found in the selected calendars."
            }
        }
    }

    struct CalendarInfo: Identifiable, Equatable, Sendable {
        var id: String
        var title: String
        var source: String
    }

    /// Horizon for the overlay: today through one year ahead (recurring events expand).
    static let horizonDays = 365

    static func requestAccess() async throws -> Bool {
        let store = EKEventStore()
        return try await store.requestFullAccessToEvents()
    }

    static func authorizationGranted() -> Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    static func listCalendars() -> [CalendarInfo] {
        let store = EKEventStore()
        return store.calendars(for: .event)
            .sorted {
                if $0.source.title != $1.source.title {
                    return $0.source.title.localizedStandardCompare($1.source.title)
                        == .orderedAscending
                }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
            .map {
                CalendarInfo(
                    id: $0.calendarIdentifier,
                    title: $0.title,
                    source: $0.source.title
                )
            }
    }

    /// Fetch events for the given calendar identifiers into overlay rows.
    static func fetchEvents(
        calendarIdentifiers: [String],
        now: Date = Date(),
        calendar: Calendar = When.calendar
    ) throws -> (events: [CalendarEvent], sourceName: String) {
        guard !calendarIdentifiers.isEmpty else {
            throw ImportError.noCalendars
        }
        let store = EKEventStore()
        let selected = store.calendars(for: .event)
            .filter { calendarIdentifiers.contains($0.calendarIdentifier) }
        guard !selected.isEmpty else {
            throw ImportError.noCalendars
        }

        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: horizonDays, to: start) else {
            throw ImportError.noEvents
        }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: selected)
        let ekEvents = store.events(matching: predicate)
        let drafts = ekEvents.map { ev in
            // Recurring events share `eventIdentifier` across occurrences — stamp
            // the start so ForEach / Identifiable stay unique per day.
            let base = ev.eventIdentifier ?? ev.calendarItemIdentifier
            let day = When.toLocalDate(ev.startDate, calendar: calendar)
            return CalendarEvents.Draft(
                uid: "\(base)@\(day)",
                title: ev.title ?? "",
                start: ev.startDate,
                isAllDay: ev.isAllDay
            )
        }
        let mapped = CalendarEvents.map(drafts, calendar: calendar)
        let sourceName = sourceLabel(for: selected)
        return (mapped, sourceName)
    }

    private static func sourceLabel(for calendars: [EKCalendar]) -> String {
        if calendars.count == 1 {
            return calendars[0].title
        }
        if calendars.count <= 3 {
            return calendars.map(\.title).joined(separator: ", ")
        }
        return "\(calendars.count) calendars"
    }
}
#endif
