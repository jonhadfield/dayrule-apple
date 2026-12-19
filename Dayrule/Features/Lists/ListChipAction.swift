import Foundation

/// Which sheet a list trailing chip opens.
/// Deadline chips must not open When (Inbox / overdue flag footgun).
enum ListChipAction: Equatable, Sendable {
    case when
    case deadline
    case reminder
}

/// Scheduled trailing chip: a sheet, or a month-bucket day that stays on screen.
enum ScheduledChipRoute: Equatable, Sendable {
    case sheet(ListChipAction)
    /// Repeat templates keep the next-occurrence day in month groups; When
    /// belongs on instances, so the day is a label rather than a sheet.
    case dayLabel
}

enum ListChipRouting {
    /// Inbox chips are always deadlines.
    static func inboxDeadline(isOverdue: Bool) -> ListChipAction {
        _ = isOverdue
        return .deadline
    }

    /// Today: overdue flag → Deadline; late When → When; bare Today → When
    /// unless only a deadline made it due today.
    static func today(
        deadlineOverdue: Bool,
        startLate: Bool,
        startIsToday: Bool,
        deadlineIsToday: Bool,
        hasDeadline: Bool
    ) -> ListChipAction {
        if deadlineOverdue { return .deadline }
        if startLate { return .when }
        if startIsToday || deadlineIsToday {
            if deadlineIsToday, !startIsToday { return .deadline }
            return .when
        }
        if hasDeadline { return .deadline }
        return .when
    }

    /// Scheduled: reminder clock → Reminder; day / Tonight → When; flag → Deadline.
    /// Reminder beats the month day chip — the section header already names the day.
    /// Month-bucket templates still show that day as a label.
    static func scheduled(
        showDayChip: Bool,
        isTemplate: Bool,
        tonight: Bool,
        hasReminderClock: Bool,
        hasDeadline: Bool
    ) -> ScheduledChipRoute? {
        if isTemplate { return showDayChip ? .dayLabel : nil }
        if hasReminderClock { return .sheet(.reminder) }
        if showDayChip { return .sheet(.when) }
        if tonight { return .sheet(.when) }
        if hasDeadline { return .sheet(.deadline) }
        return nil
    }
}
