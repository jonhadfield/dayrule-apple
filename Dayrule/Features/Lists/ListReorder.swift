import Foundation

/// Pure helpers for list drag / VoiceOver reorder (web `arrayMove` + `commands.reorder`).
enum ListReorder {
    /// dnd-kit `arrayMove`: remove at `from`, insert at `to` on the shortened array.
    static func arrayMove<T>(_ items: [T], from: Int, to: Int) -> [T] {
        guard items.indices.contains(from), to >= 0, to <= items.count else { return items }
        var next = items
        let moved = next.remove(at: from)
        let insertAt = min(max(0, to), next.count)
        next.insert(moved, at: insertAt)
        return next
    }

    /// Neighbours after moving `id` onto `onto` within `peers` (drop-on-row).
    static func neighbours(
        peers: [ID],
        dragging id: ID,
        onto: ID
    ) -> (before: ID?, after: ID?)? {
        guard id != onto,
              let from = peers.firstIndex(of: id),
              let to = peers.firstIndex(of: onto)
        else { return nil }
        let moved = arrayMove(peers, from: from, to: to)
        guard let i = moved.firstIndex(of: id) else { return nil }
        return (
            before: i > 0 ? moved[i - 1] : nil,
            after: i + 1 < moved.count ? moved[i + 1] : nil
        )
    }

    /// Equatable rows can retain their actions across reorders. Resolve the
    /// current list or heading when VoiceOver invokes the action.
    @MainActor
    static func moveActions(
        id: ID,
        peers: @escaping () -> [ID],
        apply: @escaping (_ before: ID?, _ after: ID?) -> Void
    ) -> [RowAction] {
        func move(by offset: Int) {
            let current = peers()
            guard let index = current.firstIndex(of: id),
                  current.indices.contains(index + offset),
                  let next = neighbours(peers: current, dragging: id, onto: current[index + offset])
            else { return }
            apply(next.before, next.after)
        }
        return [
            RowAction(name: "Move up") { move(by: -1) },
            RowAction(name: "Move down") { move(by: 1) },
        ]
    }

    /// Neighbours after moving `id` to a reorder destination in `peers`.
    /// `before` is the item that should follow `id`; `atEnd` sends `id` last.
    static func neighbours(
        peers: [ID],
        dragging id: ID,
        before onto: ID?,
        atEnd: Bool
    ) -> (before: ID?, after: ID?)? {
        guard let from = peers.firstIndex(of: id) else { return nil }
        let to: Int
        if atEnd {
            to = peers.count
        } else if let onto, let index = peers.firstIndex(of: onto) {
            guard id != onto else { return nil }
            // Native `.before` uses the original array. `arrayMove` inserts after removal.
            to = from < index ? index - 1 : index
        } else {
            return nil
        }
        let moved = arrayMove(peers, from: from, to: to)
        guard moved != peers, let i = moved.firstIndex(of: id) else { return nil }
        return (
            before: i > 0 ? moved[i - 1] : nil,
            after: i + 1 < moved.count ? moved[i + 1] : nil
        )
    }

    /// Neighbours after a SwiftUI `onMove` of one index in `peers`.
    static func neighbours(
        peers: [ID],
        source: IndexSet,
        destination: Int
    ) -> (id: ID, before: ID?, after: ID?)? {
        guard let from = source.first, peers.indices.contains(from) else { return nil }
        let id = peers[from]
        var dest = destination
        if from < dest { dest -= 1 }
        let moved = arrayMove(peers, from: from, to: dest)
        guard let i = moved.firstIndex(of: id) else { return nil }
        return (
            id: id,
            before: i > 0 ? moved[i - 1] : nil,
            after: i + 1 < moved.count ? moved[i + 1] : nil
        )
    }

    /// Order field for a list surface (web `orderField`).
    static func orderField(for list: ListName) -> Commands.OrderField {
        list == .today ? .todayOrder : .order
    }

    enum ListEdge: Sendable {
        case top
        case bottom
    }

    /// Peers that share a sortable group with `id`. Empty when `id` is missing.
    static func peers(containing id: ID, in groups: [[ID]]) -> [ID] {
        groups.first { $0.contains(id) } ?? []
    }

    /// Neighbours after sending `id` to the first or last place in `peers`.
    /// `nil` when the item is missing, alone, or already at that edge.
    static func neighbours(
        peers: [ID],
        id: ID,
        to edge: ListEdge
    ) -> (before: ID?, after: ID?)? {
        guard peers.count > 1, let index = peers.firstIndex(of: id) else { return nil }
        switch edge {
        case .top:
            guard index != 0 else { return nil }
            return (before: nil, after: peers.first)
        case .bottom:
            guard index != peers.count - 1 else { return nil }
            return (before: peers.last, after: nil)
        }
    }

    /// Lists that support in-list drag reorder (not Done / Trash / Scheduled groups).
    static func allowsDrag(in list: ListName) -> Bool {
        switch list {
        case .inbox, .today, .backlog, .notNow:
            return true
        case .scheduled, .done, .trash:
            return false
        }
    }
}
