import Foundation

/// None, one shared value, or mixed values across a selection.
enum SharedSelection<Value: Equatable & Sendable>: Equatable, Sendable {
    case none
    case common(Value)
    case mixed(count: Int)

    static func reduce(_ values: [Value?]) -> SharedSelection<Value> {
        guard !values.isEmpty else { return .none }
        if values.allSatisfy({ $0 == nil }) { return .none }
        guard let first = values[0], values.allSatisfy({ $0 == first }) else {
            return .mixed(count: values.count)
        }
        return .common(first)
    }

    static func reduceKeys(_ values: [Value]) -> SharedSelection<Value> {
        guard let first = values.first else { return .none }
        if values.allSatisfy({ $0 == first }) { return .common(first) }
        return .mixed(count: values.count)
    }
}

/// Visible When for one to-do or project. Dates are compared before labels.
enum WhenKey: Equatable, Sendable {
    case dated(LocalDate)
    case backlog
    case notNow
    case inbox
    case unset
}

/// Row the When sheet can mark as selected.
enum WhenChoice: Equatable, Sendable {
    case today, tomorrow, pickDate, backlog, notNow, inbox
}

struct WhenSnapshot: Equatable, Sendable {
    var start: StartBucket
    var startDate: LocalDate?
    var tonight: Bool
}

enum DeadlineCommit: Equatable, Sendable {
    case invalid(String)
    case unchanged
    case write(LocalDate?)
    case needsChoice
}

/// Sheet-layer date decisions. Shared commands still stamp timestamps, so the
/// sheets skip a write when the visible date is already the proposed value.
enum DateSheetState {
    static let mixedDatesPrefix = "Different dates"

    static func mixedLabel(count: Int) -> String {
        "\(mixedDatesPrefix) · \(count) selected"
    }

    static func deadline(of id: ID, in entities: Entities) -> LocalDate? {
        entities.todos[id]?.deadline ?? entities.projects[id]?.deadline
    }

    static func deadlines(ids: [ID], in entities: Entities) -> [LocalDate?] {
        ids.map { deadline(of: $0, in: entities) }
    }

    static func deadlineSelection(ids: [ID], in entities: Entities) -> SharedSelection<LocalDate> {
        SharedSelection.reduce(deadlines(ids: ids, in: entities))
    }

    static func anyHasDeadline(ids: [ID], in entities: Entities) -> Bool {
        deadlines(ids: ids, in: entities).contains { $0 != nil }
    }

    static func whenSnapshot(of id: ID, in entities: Entities) -> WhenSnapshot? {
        if let todo = entities.todos[id] {
            return WhenSnapshot(start: todo.start, startDate: todo.startDate, tonight: todo.tonight)
        }
        if let project = entities.projects[id] {
            return WhenSnapshot(start: project.start, startDate: project.startDate, tonight: project.tonight)
        }
        return nil
    }

    static func whenSnapshots(ids: [ID], in entities: Entities) -> [WhenSnapshot] {
        ids.compactMap { whenSnapshot(of: $0, in: entities) }
    }

    static func whenKey(_ item: WhenSnapshot) -> WhenKey {
        if item.start == .later { return .notNow }
        if item.start == .inbox { return .inbox }
        if let startDate = item.startDate { return .dated(startDate) }
        if item.start == .ready { return .backlog }
        return .unset
    }

    static func whenSelection(ids: [ID], in entities: Entities) -> SharedSelection<WhenKey> {
        SharedSelection.reduceKeys(whenSnapshots(ids: ids, in: entities).map(whenKey))
    }

    /// Past dates keep the existing Today label. Future dates other than
    /// tomorrow stay on Pick a date, but only when every item shares that date.
    static func whenChoice(for key: WhenKey, today: LocalDate) -> WhenChoice? {
        switch key {
        case .notNow: return .notNow
        case .inbox: return .inbox
        case .backlog: return .backlog
        case .unset: return nil
        case .dated(let date):
            if date == today || date < today { return .today }
            if date == When.addLocalDays(today, 1) { return .tomorrow }
            return .pickDate
        }
    }

    static func selectedWhenChoice(ids: [ID], in entities: Entities, today: LocalDate) -> WhenChoice? {
        guard case .common(let key) = whenSelection(ids: ids, in: entities) else { return nil }
        return whenChoice(for: key, today: today)
    }

    /// Seed the When calendar from one shared future date.
    static func whenPickerSeed(ids: [ID], in entities: Entities, today: LocalDate) -> LocalDate? {
        guard case .common(.dated(let date)) = whenSelection(ids: ids, in: entities),
              date > today
        else { return nil }
        return date
    }

    static func parseDeadline(_ text: String, today: Date) -> DeadlineCommit {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .needsChoice }
        guard let result = When.parseWhen(trimmed, today: today) else {
            return .invalid("Couldn’t understand that date.")
        }
        switch result {
        case .today:
            return .write(When.toLocalDate(today))
        case .date(let date):
            return .write(date)
        case .later:
            return .invalid("Use a calendar date for a deadline.")
        }
    }

    /// Save / Return / Apply share this decision. Nonempty typed input must parse.
    /// Mixed selections need typed text or a deliberate calendar change.
    static func deadlineCommit(
        typed: String,
        pickerDate: LocalDate,
        current: [LocalDate?],
        calendarChosen: Bool,
        today: Date = Date()
    ) -> DeadlineCommit {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let proposed: LocalDate
        if !trimmed.isEmpty {
            switch parseDeadline(trimmed, today: today) {
            case .invalid(let message):
                return .invalid(message)
            case .write(let date?):
                proposed = date
            case .write(nil), .unchanged, .needsChoice:
                return .invalid("Couldn’t understand that date.")
            }
        } else {
            let selection = SharedSelection.reduce(current)
            if case .mixed = selection, !calendarChosen {
                return .needsChoice
            }
            proposed = pickerDate
        }
        if current.allSatisfy({ $0 == proposed }) {
            return .unchanged
        }
        return .write(proposed)
    }

    static func deadlineAlreadyApplied(current: [LocalDate?], proposed: LocalDate?) -> Bool {
        !current.isEmpty && current.allSatisfy { $0 == proposed }
    }

    /// Today ordering and Tonight stay real changes. A matching visible When is not.
    static func whenAlreadyApplied(_ item: WhenSnapshot, when: Commands.When, today: LocalDate) -> Bool {
        switch when {
        case .today:
            return item.startDate == today && !item.tonight
        case .date(let date):
            return item.startDate == date && !item.tonight
        case .later:
            return item.start == .later && item.startDate == nil && !item.tonight
        case .ready:
            return item.start == .ready && item.startDate == nil && !item.tonight
        case .inbox:
            return item.start == .inbox && item.startDate == nil && !item.tonight
        case .clear:
            return item.startDate == nil && !item.tonight
        }
    }

    static func whenAlreadyApplied(ids: [ID], in entities: Entities, when: Commands.When, today: LocalDate) -> Bool {
        let items = whenSnapshots(ids: ids, in: entities)
        return !items.isEmpty && items.allSatisfy { whenAlreadyApplied($0, when: when, today: today) }
    }
}
