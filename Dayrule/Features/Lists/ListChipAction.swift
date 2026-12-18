import Foundation

/// Which sheet a list trailing chip opens.
/// Deadline chips must not open When (Inbox / overdue flag footgun).
enum ListChipAction: Equatable, Sendable {
    case when
    case deadline
    case reminder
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
    static func scheduled(
        showDayChip: Bool,
        isTemplate: Bool,
        tonight: Bool,
        hasReminderClock: Bool,
        hasDeadline: Bool
    ) -> ListChipAction? {
        if isTemplate { return nil }
        if hasReminderClock { return .reminder }
        if showDayChip { return .when }
        if tonight { return .when }
        if hasDeadline { return .deadline }
        return nil
    }
}
