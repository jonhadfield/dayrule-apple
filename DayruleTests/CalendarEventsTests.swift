import Foundation
import Testing
@testable import Dayrule

@Suite("Calendar overlay mapping")
struct CalendarEventsTests {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        c.firstWeekday = 2
        return c
    }

    @Test("maps timed and all-day drafts to overlay rows")
    func mapDrafts() {
        let cal = utc
        let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9, minute: 30))!
        let allDay = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 0, minute: 0))!
        let mapped = CalendarEvents.map(
            [
                .init(uid: "a", title: " Stand-up ", start: start, isAllDay: false),
                .init(uid: "b", title: "Holiday", start: allDay, isAllDay: true),
                .init(uid: "c", title: "  ", start: start, isAllDay: false),
            ],
            calendar: cal
        )
        #expect(mapped.count == 2)
        #expect(mapped[0].uid == "a")
        #expect(mapped[0].title == "Stand-up")
        #expect(mapped[0].date == "2026-12-13")
        #expect(mapped[0].time == "09:30")
        #expect(mapped[1].uid == "b")
        #expect(mapped[1].date == "2026-12-14")
        #expect(mapped[1].time == nil)
    }

    @Test("filters by date for Today / Scheduled")
    func filters() {
        let events: [CalendarEvent] = [
            .init(uid: "1", title: "Today", date: "2026-12-13", time: "09:00"),
            .init(uid: "2", title: "Tomorrow", date: "2026-12-14", time: nil),
            .init(uid: "3", title: "Later", date: "2026-12-20", time: "15:00"),
        ]
        #expect(CalendarEvents.onDate(events, "2026-12-13").map(\.uid) == ["1"])
        #expect(CalendarEvents.afterDate(events, "2026-12-13").map(\.uid) == ["2", "3"])
        let grouped = CalendarEvents.groupedByDate(events)
        #expect(grouped["2026-12-14"]?.map(\.uid) == ["2"])
        #expect(grouped.keys.sorted() == ["2026-12-13", "2026-12-14", "2026-12-20"])
    }

    @Test("sorts by date, then time, then title")
    func sortOrder() {
        let cal = utc
        let day = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 10, minute: 0))!
        let earlier = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 8, minute: 0))!
        let mapped = CalendarEvents.map(
            [
                .init(uid: "z", title: "Zebra", start: day, isAllDay: false),
                .init(uid: "a", title: "Alpha", start: day, isAllDay: false),
                .init(uid: "m", title: "Morning", start: earlier, isAllDay: false),
            ],
            calendar: cal
        )
        #expect(mapped.map(\.uid) == ["m", "a", "z"])
    }
}
