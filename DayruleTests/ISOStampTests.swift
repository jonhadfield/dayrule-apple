import Foundation
import Testing
@testable import Dayrule

@Suite("ISOStamp")
struct ISOStampTests {
    @Test func formatIncludesMillisecondsAndZ() {
        let date = Date(timeIntervalSince1970: 1_700_000_000.123)
        let stamp = ISOStamp.format(date)
        #expect(stamp.hasSuffix("Z"))
        #expect(stamp.contains("."))
        #expect(ISOStamp.parseDate(stamp) != nil)
    }

    @Test func parsePrefersFractionalThenPlain() {
        #expect(ISOStamp.parseDate("2026-10-04T10:00:00.000Z") != nil)
        #expect(ISOStamp.parseDate("2026-10-04T10:00:00Z") != nil)
        #expect(ISOStamp.parseDate("2026-10-04") == nil)
    }

    @Test func dailyDoneUsesCompletedLocalDay() {
        var e = Entities.empty()
        e.settings.moveToDone = .daily
        e.todos["t1"] = EntityJSON.decodeTodo([
            "type": "todo",
            "id": "t1",
            "createdAt": "2026-10-04T09:00:00.000Z",
            "updatedAt": "2026-10-04T10:00:00.000Z",
            "title": "Done yesterday",
            "notes": "",
            "status": "completed",
            "start": "ready",
            "tonight": false,
            "tagIds": [] as [String],
            "order": "a0",
            "completedAt": "2026-10-04T10:00:00.000Z",
        ], id: "t1")
        let sameDay = Lists.Context(today: "2026-10-04", keepVisible: nil)
        let nextDay = Lists.Context(today: "2026-10-05", keepVisible: nil)
        #expect(!Lists.isInDone(e, .todo(e.todos["t1"]!), sameDay))
        #expect(Lists.isInDone(e, .todo(e.todos["t1"]!), nextDay))
        #expect(Lists.doneList(e, nextDay).flatMap(\.items).map(\.id) == ["t1"])
    }
}
