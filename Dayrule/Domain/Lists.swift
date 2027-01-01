import Foundation

/// List selectors (web `domain/lists.ts`, PLAN §5.2).
enum Lists {
    struct Context: Equatable, Sendable {
        var today: LocalDate
        var keepVisible: Set<ID>?
    }

    // MARK: - Effective state

    static func projectOf(_ e: Entities, _ t: Todo) -> Project? {
        guard let id = t.projectId else { return nil }
        return e.projects[id]
    }

    private static func areaTrashed(_ e: Entities, _ areaId: ID?) -> Bool {
        guard let areaId, let a = e.areas[areaId] else { return false }
        return a.trashedAt != nil
    }

    static func isTrashed(_ e: Entities, _ item: ListItem) -> Bool {
        if item.trashedAt != nil { return true }
        if let p = item.asProject {
            return areaTrashed(e, p.areaId)
        }
        if let t = item.asTodo {
            if let project = projectOf(e, t) {
                return isTrashed(e, .project(project))
            }
            return areaTrashed(e, t.areaId)
        }
        return false
    }

    private static func localDateOf(_ ts: String) -> LocalDate {
        // ISO timestamps → local calendar day (web uses `new Date(ts)`).
        if let d = ISOStamp.parseDate(ts) {
            return When.toLocalDate(d)
        }
        // Already a date or truncated "YYYY-MM-DD…"
        return String(ts.prefix(10))
    }

    static func isInDone(_ e: Entities, _ item: ListItem, _ ctx: Context) -> Bool {
        if item.status == .open || item.completedAt == nil { return false }
        if ctx.keepVisible?.contains(item.id) == true { return false }
        switch e.settings.moveToDone {
        case .immediately:
            return true
        case .daily:
            return localDateOf(item.completedAt!) < ctx.today
        case .manually:
            guard let at = e.settings.lastMovedToDoneAt else { return false }
            return item.completedAt! <= at
        }
    }

    static func isTemplate(_ item: ListItem) -> Bool {
        item.asTodo?.repeat != nil
    }

    static func isVisible(_ e: Entities, _ item: ListItem, _ ctx: Context) -> Bool {
        if isTemplate(item) || isTrashed(e, item) || isInDone(e, item, ctx) { return false }
        if let t = item.asTodo, let project = projectOf(e, t) {
            if project.status != .open, isInDone(e, .project(project), ctx) {
                return false
            }
        }
        return true
    }

    static func effectiveStart(_ e: Entities, _ item: ListItem) -> StartBucket {
        if let t = item.asTodo {
            if projectOf(e, t)?.start == .later { return .later }
            if t.start == .inbox, t.projectId != nil || t.areaId != nil {
                return .ready
            }
            return t.start
        }
        return item.start
    }

    private static func byOrder(_ a: ListItem, _ b: ListItem) -> Bool {
        let c = Order.compareKeys(a.order, b.order)
        if c != 0 { return c < 0 }
        return Order.compareKeys(a.id, b.id) < 0
    }

    private static func byTodayOrder(_ a: ListItem, _ b: ListItem) -> Bool {
        let c = Order.compareKeys(a.todayOrder ?? a.order, b.todayOrder ?? b.order)
        if c != 0 { return c < 0 }
        return Order.compareKeys(a.id, b.id) < 0
    }

    private static func items(_ e: Entities) -> [ListItem] {
        e.todos.values.map(ListItem.todo) + e.projects.values.map(ListItem.project)
    }

    // MARK: - Lists

    static func inbox(_ e: Entities, _ ctx: Context) -> [Todo] {
        e.todos.values
            .filter { isVisible(e, .todo($0), ctx) && effectiveStart(e, .todo($0)) == .inbox }
            .sorted { byOrder(.todo($0), .todo($1)) }
    }

    /// Open Inbox membership without sorting — used to choose All clear.
    static func openInboxCount(_ e: Entities, _ ctx: Context) -> Int {
        e.todos.values.filter {
            $0.status == .open
                && isVisible(e, .todo($0), ctx)
                && effectiveStart(e, .todo($0)) == .inbox
        }.count
    }

    private static func isDueToday(_ item: ListItem, _ ctx: Context) -> Bool {
        (item.startDate.map { $0 <= ctx.today } ?? false)
            || (item.deadline.map { $0 <= ctx.today } ?? false)
    }

    static func today(_ e: Entities, _ ctx: Context) -> [ListItem] {
        items(e)
            .filter {
                isVisible(e, $0, ctx)
                    && effectiveStart(e, $0) != .later
                    && isDueToday($0, ctx)
            }
            .sorted(by: byTodayOrder)
    }

    /// Open Today membership, including projects, without sorting.
    static func openTodayCount(_ e: Entities, _ ctx: Context) -> Int {
        items(e).filter {
            $0.status == .open
                && isVisible(e, $0, ctx)
                && effectiveStart(e, $0) != .later
                && isDueToday($0, ctx)
        }.count
    }

    static func isOverdue(_ item: ListItem, _ ctx: Context) -> Bool {
        item.status == .open
            && item.deadline.map { $0 < ctx.today } == true
    }

    struct DayGroup: Equatable, Sendable {
        var date: LocalDate
        var items: [ListItem]
    }

    struct MonthGroup: Equatable, Sendable {
        var month: String
        var items: [ListItem]
    }

    struct ScheduledList: Equatable, Sendable {
        var days: [DayGroup]
        var months: [MonthGroup]
        var waiting: [ListItem]
    }

    static func scheduledDate(_ i: ListItem) -> LocalDate? {
        if let t = i.asTodo, let r = t.repeat { return r.next }
        return i.startDate
    }

    private static func isScheduledMember(_ e: Entities, _ i: ListItem, _ ctx: Context) -> Bool {
        guard i.status == .open, effectiveStart(e, i) != .later else { return false }
        guard let date = scheduledDate(i), date > ctx.today else { return false }
        return isTemplate(i) ? !isTrashed(e, i) : isVisible(e, i, ctx)
    }

    private static func isWaitingRepeat(_ e: Entities, _ t: Todo) -> Bool {
        guard let r = t.repeat else { return false }
        return r.next == nil && !isTrashed(e, .todo(t))
    }

    static func scheduled(_ e: Entities, _ ctx: Context) -> ScheduledList {
        let scheduled = items(e)
            .filter { isScheduledMember(e, $0, ctx) }
            .sorted {
                let c = Order.compareKeys(scheduledDate($0) ?? "", scheduledDate($1) ?? "")
                if c != 0 { return c < 0 }
                return byOrder($0, $1)
            }

        let days: [DayGroup] = (1...7).map { n in
            let date = When.addLocalDays(ctx.today, n)
            return DayGroup(date: date, items: scheduled.filter { scheduledDate($0) == date })
        }
        let lastDay = days.last?.date ?? ctx.today

        var months: [MonthGroup] = []
        for i in scheduled {
            guard let d = scheduledDate(i), d > lastDay else { continue }
            let month = String(d.prefix(7))
            if let last = months.indices.last, months[last].month == month {
                months[last].items.append(i)
            } else {
                months.append(MonthGroup(month: month, items: [i]))
            }
        }

        let waiting = e.todos.values
            .filter { isWaitingRepeat(e, $0) }
            .map(ListItem.todo)
            .sorted(by: byOrder)

        return ScheduledList(days: days, months: months, waiting: waiting)
    }

    enum Container: Equatable, Sendable {
        case none
        case area(Area)
        case project(Project)
    }

    struct Group: Equatable, Sendable {
        var container: Container
        var todos: [Todo]
    }

    private static func isAvailable(_ e: Entities, _ t: Todo, _ ctx: Context) -> Bool {
        isVisible(e, .todo(t), ctx)
            && effectiveStart(e, .todo(t)) == .ready
            && (t.startDate == nil || t.startDate! <= ctx.today)
    }

    static func backlog(_ e: Entities, _ ctx: Context) -> [Group] {
        var groups: [String: Group] = [:]

        for t in e.todos.values {
            guard isBacklogMember(e, t, ctx) else { continue }
            let project = projectOf(e, t)
            let area = t.areaId.flatMap { e.areas[$0] }
            let key = project.map { "p:\($0.id)" } ?? area.map { "a:\($0.id)" } ?? "none"
            let container: Container = {
                if let project { return .project(project) }
                if let area { return .area(area) }
                return .none
            }()
            groups[key, default: Group(container: container, todos: [])].todos.append(t)
        }

        func rank(_ g: Group) -> (Int, String, String) {
            switch g.container {
            case .none: return (0, "", "")
            case .area(let a): return (1, a.order, "")
            case .project(let p):
                let area = p.areaId.flatMap { e.areas[$0] }
                return (area != nil ? 1 : 2, area?.order ?? "", p.order)
            }
        }

        return groups.values
            .map { Group(container: $0.container, todos: $0.todos.sorted { byOrder(.todo($0), .todo($1)) }) }
            .sorted {
                let ra = rank($0), rb = rank($1)
                if ra.0 != rb.0 { return ra.0 < rb.0 }
                let c1 = Order.compareKeys(ra.1, rb.1)
                if c1 != 0 { return c1 < 0 }
                return Order.compareKeys(ra.2, rb.2) < 0
            }
    }

    struct NotNowList: Equatable, Sendable {
        var projects: [Project]
        var todos: [Todo]
    }

    private static func isNotNowProject(_ e: Entities, _ p: Project, _ ctx: Context) -> Bool {
        isVisible(e, .project(p), ctx) && p.start == .later
    }

    private static func isNotNowTodo(_ e: Entities, _ t: Todo, _ ctx: Context) -> Bool {
        isVisible(e, .todo(t), ctx)
            && t.start == .later
            && projectOf(e, t)?.start != .later
    }

    static func notNow(_ e: Entities, _ ctx: Context) -> NotNowList {
        NotNowList(
            projects: e.projects.values
                .filter { isNotNowProject(e, $0, ctx) }
                .sorted { byOrder(.project($0), .project($1)) },
            todos: e.todos.values
                .filter { isNotNowTodo(e, $0, ctx) }
                .sorted { byOrder(.todo($0), .todo($1)) }
        )
    }

    struct DoneDay: Equatable, Sendable {
        var date: LocalDate
        var items: [ListItem]
    }

    private static func isDoneMember(_ e: Entities, _ item: ListItem, _ ctx: Context) -> Bool {
        !isTrashed(e, item) && isInDone(e, item, ctx)
    }

    static func doneList(_ e: Entities, _ ctx: Context) -> [DoneDay] {
        let logged = items(e)
            .filter { isDoneMember(e, $0, ctx) }
            .sorted { Order.compareKeys($1.completedAt ?? "", $0.completedAt ?? "") < 0 }

        var days: [DoneDay] = []
        for i in logged {
            let date = localDateOf(i.completedAt ?? "")
            if let last = days.indices.last, days[last].date == date {
                days[last].items.append(i)
            } else {
                days.append(DoneDay(date: date, items: [i]))
            }
        }
        return days
    }

    struct TrashList: Equatable, Sendable {
        var areas: [Area]
        var items: [ListItem]
    }

    static func trash(_ e: Entities) -> TrashList {
        TrashList(
            areas: e.areas.values.filter { $0.trashedAt != nil }
                .sorted { Order.compareKeys($1.trashedAt ?? "", $0.trashedAt ?? "") < 0 },
            items: items(e).filter { $0.trashedAt != nil }
                .sorted { Order.compareKeys($1.trashedAt ?? "", $0.trashedAt ?? "") < 0 }
        )
    }

    struct SidebarCounts: Equatable, Sendable {
        var inbox: Int
        var today: Int
        /// Open Today items with a deadline before today (red sidebar badge).
        /// Past When alone is not counted — Today shows a clock “late” chip instead.
        var overdue: Int
    }

    static func sidebarCounts(_ e: Entities, _ ctx: Context) -> SidebarCounts {
        SidebarCounts(
            inbox: openInboxCount(e, ctx),
            today: openTodayCount(e, ctx),
            overdue: items(e).filter {
                isOverdue($0, ctx)
                    && isVisible(e, $0, ctx)
                    && effectiveStart(e, $0) != .later
                    && isDueToday($0, ctx)
            }.count
        )
    }

    /// Open items on Scheduled (day buckets + later months + waiting repeats).
    /// Used by count-only widgets — never titles. Does not sort or group.
    static func scheduledOpenCount(_ e: Entities, _ ctx: Context) -> Int {
        items(e).filter { isScheduledMember(e, $0, ctx) }.count
            + e.todos.values.filter { isWaitingRepeat(e, $0) }.count
    }

    private static func isBacklogMember(_ e: Entities, _ t: Todo, _ ctx: Context) -> Bool {
        guard isAvailable(e, t, ctx) else { return false }
        if let project = projectOf(e, t), project.status != .open { return false }
        return true
    }

    /// Ready undated to-dos on Backlog, without grouping or sorting.
    static func backlogOpenCount(_ e: Entities, _ ctx: Context) -> Int {
        e.todos.values.filter { isBacklogMember(e, $0, ctx) }.count
    }

    /// Later projects plus loose Later to-dos, without sorting.
    static func notNowCount(_ e: Entities, _ ctx: Context) -> Int {
        e.projects.values.filter { isNotNowProject(e, $0, ctx) }.count
            + e.todos.values.filter { isNotNowTodo(e, $0, ctx) }.count
    }

    /// Done items, without day grouping or sorting. Honours `keepVisible`.
    static func doneCount(_ e: Entities, _ ctx: Context) -> Int {
        items(e).filter { isDoneMember(e, $0, ctx) }.count
    }

    /// Directly trashed areas and items, without sorting.
    static func trashCount(_ e: Entities) -> Int {
        e.areas.values.filter { $0.trashedAt != nil }.count
            + items(e).filter { $0.trashedAt != nil }.count
    }

    // MARK: - Project / area views

    struct HeadingGroup: Equatable, Sendable {
        var heading: Heading
        var todos: [Todo]
    }

    struct ProjectView: Equatable, Sendable {
        var project: Project
        /// Project to-dos not under an active (non-archived) heading.
        var todos: [Todo]
        var headings: [HeadingGroup]
    }

    /// Group a project's visible to-dos under non-archived headings (web `projectView`).
    static func projectView(_ e: Entities, _ projectId: ID, _ ctx: Context) -> ProjectView? {
        guard let project = e.projects[projectId] else { return nil }

        let todos = e.todos.values
            .filter {
                $0.projectId == projectId
                    && !isTrashed(e, .todo($0))
                    && !isInDone(e, .todo($0), ctx)
            }
            .sorted { byOrder(.todo($0), .todo($1)) }

        let headings = e.headings.values
            .filter { $0.projectId == projectId && !$0.archived }
            .sorted { Order.compareKeys($0.order, $1.order) < 0 }

        let headingIds = Set(headings.map(\.id))
        return ProjectView(
            project: project,
            todos: todos.filter { t in
                guard let hid = t.headingId else { return true }
                return !headingIds.contains(hid)
            },
            headings: headings.map { heading in
                HeadingGroup(
                    heading: heading,
                    todos: todos.filter { $0.headingId == heading.id }
                )
            }
        )
    }

    struct Progress: Equatable, Sendable {
        var done: Int
        var total: Int
    }

    static func projectProgress(_ e: Entities, _ projectId: ID) -> Progress {
        var done = 0
        var total = 0
        for t in e.todos.values {
            guard t.projectId == projectId, t.trashedAt == nil else { continue }
            if t.status == .canceled { continue }
            total += 1
            if t.status == .completed { done += 1 }
        }
        return Progress(done: done, total: total)
    }

    struct AreaView: Equatable, Sendable {
        var area: Area
        var projects: [Project]
        var todos: [Todo]
    }

    /// An area's visible projects and loose to-dos (web `areaView`).
    static func areaView(_ e: Entities, _ areaId: ID, _ ctx: Context) -> AreaView? {
        guard let area = e.areas[areaId] else { return nil }
        return AreaView(
            area: area,
            projects: e.projects.values
                .filter { $0.areaId == areaId && isVisible(e, .project($0), ctx) }
                .sorted { byOrder(.project($0), .project($1)) },
            todos: e.todos.values
                .filter {
                    $0.areaId == areaId
                        && $0.projectId == nil
                        && isVisible(e, .todo($0), ctx)
                        && effectiveStart(e, .todo($0)) != .later
                }
                .sorted { byOrder(.todo($0), .todo($1)) }
        )
    }

    /// Tags on an item, including those inherited from its project and area
    /// (web `effectiveTagIds`).
    static func effectiveTagIds(_ e: Entities, _ item: ListItem) -> Set<ID> {
        var ids = Set(item.tagIds)
        let project: Project?
        if let t = item.asTodo {
            project = projectOf(e, t)
        } else {
            project = nil
        }
        if let project {
            ids.formUnion(project.tagIds)
        }
        let areaId = item.areaId ?? project?.areaId
        if let areaId, let area = e.areas[areaId] {
            ids.formUnion(area.tagIds)
        }
        return ids
    }

    struct AreaGroup: Equatable, Sendable, Identifiable {
        var area: Area
        var projects: [Project]
        var id: ID { area.id }
    }

    /// Sidebar / Browse tree: open projects that are not Later, grouped under live areas
    /// (web Sidebar). Later projects stay in Not now.
    struct BrowseTree: Equatable, Sendable {
        var looseProjects: [Project]
        var areaGroups: [AreaGroup]
    }

    static func browseTree(_ e: Entities) -> BrowseTree {
        let liveAreaIds = Set(e.areas.values.filter { $0.trashedAt == nil }.map(\.id))
        let projects = e.projects.values
            .filter {
                !isTrashed(e, .project($0)) && $0.status == .open && $0.start != .later
            }
            .sorted { byOrder(.project($0), .project($1)) }
        let loose = projects.filter { project in
            guard let areaId = project.areaId else { return true }
            return !liveAreaIds.contains(areaId)
        }
        let groups = e.areas.values
            .filter { $0.trashedAt == nil }
            .sorted { byOrderKeys($0.order, $0.id, $1.order, $1.id) }
            .map { area in
                AreaGroup(area: area, projects: projects.filter { $0.areaId == area.id })
            }
        return BrowseTree(looseProjects: loose, areaGroups: groups)
    }

    private static func byOrderKeys(_ aOrder: OrderKey, _ aId: ID, _ bOrder: OrderKey, _ bId: ID) -> Bool {
        let c = Order.compareKeys(aOrder, bOrder)
        if c != 0 { return c < 0 }
        return Order.compareKeys(aId, bId) < 0
    }
}
