import Foundation
import Testing
@testable import Dayrule

@Suite("Local dates")
struct WhenDateTests {
    @Test func readsALocalCalendarDate() throws {
        let date = try #require(When.fromLocalDate("2026-10-04"))
        let parts = When.calendar.dateComponents([.year, .month, .day], from: date)
        #expect(parts.year == 2026)
        #expect(parts.month == 10)
        #expect(parts.day == 4)
    }

    @Test(arguments: ["2026/10/04", "2026-02-31", "2026-13-01", "2026-10-4", "2026-10-04T00:00:00"])
    func rejectsInvalidLocalDates(_ value: String) {
        #expect(When.fromLocalDate(value) == nil)
    }
}
