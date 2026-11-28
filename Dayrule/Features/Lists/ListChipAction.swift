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

    /// Scheduled: day / Tonight → When; reminder clock → Reminder; flag → Deadline.
    static func scheduled(
        showDayChip: Bool,
        isTemplate: Bool,
        tonight: Bool,
        hasReminderClock: Bool,
        hasDeadline: Bool
    ) -> ListChipAction? {
        if showDayChip { return .when }
        if isTemplate { return nil }
        if tonight { return .when }
        if hasReminderClock { return .reminder }
        if hasDeadline { return .deadline }
        return nil
    }
}
