import Foundation

/// Area or project currently open on the split-view stack.
enum SidebarOrgDestination: Equatable, Hashable {
    case area(ID)
    case project(ID)
}

/// One visible sidebar destination. The open area or project owns the
/// highlight; the previous list stays in memory so Back can restore it.
enum SidebarDisplayedSelection: Equatable {
    case list(ListName)
    case area(ID)
    case project(ID)
    /// The open destination is missing from the sidebar, so no row is marked.
    case unmarked

    static func resolve(
        selectedList: ListName?,
        orgPath: [SidebarOrgDestination],
        visibleAreaIDs: Set<ID>,
        visibleProjectIDs: Set<ID>
    ) -> SidebarDisplayedSelection {
        switch orgPath.last {
        case .area(let id):
            return visibleAreaIDs.contains(id) ? .area(id) : .unmarked
        case .project(let id):
            return visibleProjectIDs.contains(id) ? .project(id) : .unmarked
        case nil:
            return .list(selectedList ?? .inbox)
        }
    }

    /// Visible sidebar order: lists, then loose projects, then each area and its projects.
    static func destinations(
        lists: [ListName],
        looseProjectIDs: [ID],
        areaGroups: [(areaID: ID, projectIDs: [ID])]
    ) -> [SidebarDisplayedSelection] {
        var rows = lists.map(SidebarDisplayedSelection.list)
        rows.append(contentsOf: looseProjectIDs.map(SidebarDisplayedSelection.project))
        for group in areaGroups {
            rows.append(.area(group.areaID))
            rows.append(contentsOf: group.projectIDs.map(SidebarDisplayedSelection.project))
        }
        return rows
    }

    /// Step through the visible sidebar. A missing destination starts from the remembered list.
    func moved(
        by delta: Int,
        in destinations: [SidebarDisplayedSelection],
        fallbackList: ListName
    ) -> SidebarDisplayedSelection? {
        guard !destinations.isEmpty, delta != 0 else { return nil }
        let current = self == .unmarked ? .list(fallbackList) : self
        guard let index = destinations.firstIndex(of: current) else {
            return destinations.first
        }
        let next = index + delta
        guard destinations.indices.contains(next) else { return nil }
        return destinations[next]
    }
}
