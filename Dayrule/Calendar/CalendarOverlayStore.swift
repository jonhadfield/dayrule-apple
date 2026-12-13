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
        Self.clearLegacySourceName()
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
        // In-memory only — never persist account/source labels to disk.
        self.sourceName = sourceName
        Self.saveIdentifiers(calendarIdentifiers)
        Self.clearLegacySourceName()
        epoch &+= 1
    }

    func clear() {
        events = []
        calendarIdentifiers = []
        sourceName = nil
        Self.saveIdentifiers([])
        Self.clearLegacySourceName()
        epoch &+= 1
    }

    /// Drop in-memory titles on lock; identifiers stay so unlock can re-query EventKit.
    func clearEventsInMemory() {
        guard !events.isEmpty || sourceName != nil else { return }
        events = []
        sourceName = nil
        epoch &+= 1
    }

    // MARK: - Persist (calendar ids only)

    private static let idsKey = "dayrule.calendar-overlay.ids"
    /// Removed: earlier builds stored a source label here.
    private static let legacyNameKey = "dayrule.calendar-overlay.sourceName"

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

    private static func clearLegacySourceName() {
        UserDefaults.standard.removeObject(forKey: legacyNameKey)
    }
}
