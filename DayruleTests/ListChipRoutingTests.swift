import Testing
@testable import Dayrule

@Suite("List chip routing")
struct ListChipRoutingTests {
    @Test("Inbox deadline chips open Deadline, never When")
    func inboxDeadlineChips() {
        #expect(ListChipRouting.inboxDeadline(isOverdue: false) == .deadline)
        #expect(ListChipRouting.inboxDeadline(isOverdue: true) == .deadline)
    }

    @Test("Today overdue flag opens Deadline; late When opens When")
    func todayChips() {
        #expect(
            ListChipRouting.today(
                deadlineOverdue: true,
                startLate: false,
                startIsToday: false,
                deadlineIsToday: false,
                hasDeadline: true
            ) == .deadline
        )
        #expect(
            ListChipRouting.today(
                deadlineOverdue: false,
                startLate: true,
                startIsToday: false,
                deadlineIsToday: false,
                hasDeadline: false
            ) == .when
        )
        #expect(
            ListChipRouting.today(
                deadlineOverdue: false,
                startLate: false,
                startIsToday: false,
                deadlineIsToday: true,
                hasDeadline: true
            ) == .deadline
        )
    }

    @Test("Scheduled templates get no When/Deadline chip action")
    func scheduledTemplateHasNoChip() {
        #expect(
            ListChipRouting.scheduled(
                showDayChip: false,
                isTemplate: true,
                tonight: false,
                hasReminderClock: false,
                hasDeadline: true
            ) == nil
        )
        #expect(
            ListChipRouting.scheduled(
                showDayChip: false,
                isTemplate: false,
                tonight: false,
                hasReminderClock: false,
                hasDeadline: true
            ) == .sheet(.deadline)
        )
        #expect(
            ListChipRouting.scheduled(
                showDayChip: false,
                isTemplate: false,
                tonight: false,
                hasReminderClock: true,
                hasDeadline: false
            ) == .sheet(.reminder)
        )
    }

    @Test("Month-bucket templates keep the next-occurrence day as a label")
    func scheduledTemplateMonthDayIsLabel() {
        #expect(
            ListChipRouting.scheduled(
                showDayChip: true,
                isTemplate: true,
                tonight: false,
                hasReminderClock: false,
                hasDeadline: true
            ) == .dayLabel
        )
        #expect(
            ListChipRouting.scheduled(
                showDayChip: true,
                isTemplate: true,
                tonight: false,
                hasReminderClock: true,
                hasDeadline: false
            ) == .dayLabel
        )
    }

    @Test("Scheduled reminder clock beats month day chip")
    func scheduledReminderBeatsDayChip() {
        #expect(
            ListChipRouting.scheduled(
                showDayChip: true,
                isTemplate: false,
                tonight: false,
                hasReminderClock: true,
                hasDeadline: false
            ) == .sheet(.reminder)
        )
        #expect(
            ListChipRouting.scheduled(
                showDayChip: true,
                isTemplate: false,
                tonight: true,
                hasReminderClock: false,
                hasDeadline: false
            ) == .sheet(.when)
        )
    }
}
