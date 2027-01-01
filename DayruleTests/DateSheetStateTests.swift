import Foundation
import Testing
@testable import Dayrule

@Suite("Date sheet state")
@MainActor
struct DateSheetStateTests {
    private let todayDate = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 00:00 UTC-ish; local day via When
    private var today: LocalDate { When.toLocalDate(todayDate) }

    @Test func typedTomorrowMatchesCalendarTomorrow() throws {
        let parsed = DateSheetState.parseDeadline("tomorrow", today: todayDate)
        let tomorrow = When.addLocalDays(today, 1)
        #expect(parsed == .write(tomorrow))

        let commit = DateSheetState.deadlineCommit(
            typed: "tomorrow",
            pickerDate: today,
            current: ["2026-10-20"],
            calendarChosen: false,
            today: todayDate
        )
        #expect(commit == .write(tomorrow))
    }

    @Test func invalidTypedDeadlineWritesNothing() {
        let commit = DateSheetState.deadlineCommit(
            typed: "not a date",
            pickerDate: today,
            current: ["2026-10-20"],
            calendarChosen: false,
            today: todayDate
        )
        #expect(commit == .invalid("Couldn’t understand that date."))
    }

    @Test func laterIsRejectedForDeadlines() {
        #expect(
            DateSheetState.parseDeadline("later", today: todayDate)
                == .invalid("Use a calendar date for a deadline.")
        )
    }

    @Test func unchangedDeadlineIsANoOp() {
        let commit = DateSheetState.deadlineCommit(
            typed: "",
            pickerDate: "2026-10-20",
            current: ["2026-10-20"],
            calendarChosen: false,
            today: todayDate
        )
        #expect(commit == .unchanged)
        #expect(DateSheetState.deadlineAlreadyApplied(current: ["2026-10-20", "2026-10-20"], proposed: "2026-10-20"))
    }

    @Test func mixedDeadlinesNeedAnExplicitChoice() {
        let commit = DateSheetState.deadlineCommit(
            typed: "",
            pickerDate: today,
            current: ["2026-10-20", nil],
            calendarChosen: false,
            today: todayDate
        )
        #expect(commit == .needsChoice)

        let chosen = DateSheetState.deadlineCommit(
            typed: "",
            pickerDate: "2026-10-22",
            current: ["2026-10-20", nil],
            calendarChosen: true,
            today: todayDate
        )
        #expect(chosen == .write("2026-10-22"))
    }

    @Test func reversedIdsShareTheSameDeadlinePresentation() {
        let world = World()
        let a = world.todo(title: "A", deadline: "2026-10-20")
        let b = world.todo(title: "B", deadline: "2026-11-02")
        let forward = DateSheetState.deadlineSelection(ids: [a.id, b.id], in: world.e)
        let reverse = DateSheetState.deadlineSelection(ids: [b.id, a.id], in: world.e)
        #expect(forward == .mixed(count: 2))
        #expect(reverse == .mixed(count: 2))
        #expect(DateSheetState.anyHasDeadline(ids: [a.id, b.id], in: world.e))
    }

    @Test func unsetPlusDatedDeadlineIsMixed() {
        let world = World()
        let dated = world.todo(title: "Dated", deadline: "2026-10-20")
        let open = world.todo(title: "Open")
        #expect(
            DateSheetState.deadlineSelection(ids: [dated.id, open.id], in: world.e)
                == .mixed(count: 2)
        )
    }

    @Test func twoFutureWhenDatesAreMixedBeforeLabels() {
        let world = World()
        let first = world.todo(title: "First", start: .ready, startDate: "2026-10-20")
        let second = world.todo(title: "Second", start: .ready, startDate: "2026-11-02")
        let today = "2026-10-01"
        #expect(
            DateSheetState.whenSelection(ids: [first.id, second.id], in: world.e)
                == .mixed(count: 2)
        )
        #expect(
            DateSheetState.selectedWhenChoice(ids: [second.id, first.id], in: world.e, today: today)
                == nil
        )
        #expect(DateSheetState.mixedLabel(count: 2) == "Different dates · 2 selected")
    }

    @Test func identicalWhenDatesStayCommon() {
        let world = World()
        let first = world.todo(title: "First", start: .ready, startDate: "2026-10-20")
        let second = world.todo(title: "Second", start: .ready, startDate: "2026-10-20")
        #expect(
            DateSheetState.selectedWhenChoice(
                ids: [second.id, first.id],
                in: world.e,
                today: "2026-10-01"
            ) == .pickDate
        )
    }

    @Test func singleFutureWhenSeedsThePicker() {
        let world = World()
        let todo = world.todo(title: "Later", start: .ready, startDate: "2026-10-20")
        #expect(
            DateSheetState.whenPickerSeed(ids: [todo.id], in: world.e, today: "2026-10-01")
                == "2026-10-20"
        )
    }

    @Test func sameVisibleWhenIsAlreadyApplied() {
        let item = WhenSnapshot(start: .ready, startDate: "2026-10-20", tonight: false)
        #expect(DateSheetState.whenAlreadyApplied(item, when: .date("2026-10-20"), today: "2026-10-01"))
        #expect(!DateSheetState.whenAlreadyApplied(item, when: .today, today: "2026-10-01"))
        let tonight = WhenSnapshot(start: .ready, startDate: "2026-10-01", tonight: true)
        #expect(!DateSheetState.whenAlreadyApplied(tonight, when: .today, today: "2026-10-01"))
    }

    @Test func sameDeadlineDoesNotAddHistoryWhenTheSheetSkipsTheWrite() throws {
        let store = EntityStore(clock: StoreClock(
            now: { Date(timeIntervalSince1970: 1_700_000_000) },
            newId: { "id-fixed-0001" },
            hlc: HLC(device: "testdevice1") { 1_700_000_000_000 }
        ))
        let todo = try store.run("Add") { d, env in
            try Commands.createTodo(d, env, .init(title: "Due soon", placement: .inbox))
        }
        store.run("Deadline") { d, env in
            Commands.setDeadline(d, env, ids: [todo.id], deadline: "2026-10-20")
        }
        let history = store.past.count
        let current = DateSheetState.deadlines(ids: [todo.id], in: store.entities)
        #expect(DateSheetState.deadlineAlreadyApplied(current: current, proposed: "2026-10-20"))
        #expect(store.past.count == history)
    }
}
