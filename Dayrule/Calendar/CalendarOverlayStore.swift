import Foundation
import Observation

/// Device-local calendar overlay for Today / Scheduled (web `calendar/overlay.ts`).
/// Remembers which Apple calendars to read; event titles are never written to
/// UserDefaults — EventKit is re-queried after unlock / refresh.
@MainActor
@Observable
final class CalendarOverlayStore {
    private(set) var events: [CalendarEvent] = []
    private(set) var sourceName: String?
    private(set) var calendarIdentifiers: [String] = []
    /// Bumped whenever overlay contents change so list views refresh.
    private(set) var epoch = 0

    var isActive: Bool { !calendarIdentifiers.isEmpty }

    init() {
        calendarIdentifiers = Self.loadIdentifiers()
        sourceName = Self.loadSourceName()
    }

    func events(on date: LocalDate) -> [CalendarEvent] {
        CalendarEvents.onDate(events, date)
    }

    func eventsAfter(_ date: LocalDate) -> [CalendarEvent] {
        CalendarEvents.afterDate(events, date)
    }

    func apply(
        events: [CalendarEvent],
        calendarIdentifiers: [String],
        sourceName: String?
    ) {
        self.events = events
        self.calendarIdentifiers = calendarIdentifiers
        self.sourceName = sourceName
        Self.saveIdentifiers(calendarIdentifiers)
        Self.saveSourceName(sourceName)
        epoch &+= 1
    }

    func clear() {
        events = []
        calendarIdentifiers = []
        sourceName = nil
        Self.saveIdentifiers([])
        Self.saveSourceName(nil)
        epoch &+= 1
    }

    /// Drop in-memory titles on lock; identifiers stay so unlock can re-query EventKit.
    func clearEventsInMemory() {
        guard !events.isEmpty else { return }
        events = []
        epoch &+= 1
    }

    // MARK: - Persist (ids + label only)

    private static let idsKey = "dayrule.calendar-overlay.ids"
    private static let nameKey = "dayrule.calendar-overlay.sourceName"

    private static func loadIdentifiers() -> [String] {
        UserDefaults.standard.stringArray(forKey: idsKey) ?? []
    }

    private static func saveIdentifiers(_ ids: [String]) {
        if ids.isEmpty {
            UserDefaults.standard.removeObject(forKey: idsKey)
        } else {
            UserDefaults.standard.set(ids, forKey: idsKey)
        }
    }

    private static func loadSourceName() -> String? {
        UserDefaults.standard.string(forKey: nameKey)
    }

    private static func saveSourceName(_ name: String?) {
        if let name, !name.isEmpty {
            UserDefaults.standard.set(name, forKey: nameKey)
        } else {
            UserDefaults.standard.removeObject(forKey: nameKey)
        }
    }
}
