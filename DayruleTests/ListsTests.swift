import Foundation
import Testing
@testable import Dayrule

@Suite("Lists")
struct ListsTests {
    private let ctx = Lists.Context(today: "2026-10-04", keepVisible: nil)

    private func ids(_ items: [ListItem]) -> [String] { items.map(\.id) }
    private func ids(_ todos: [Todo]) -> [String] { todos.map(\.id) }
    private func ids(_ projects: [Project]) -> [String] { projects.map(\.id) }
    private func ids(_ areas: [Area]) -> [String] { areas.map(\.id) }

    @Test("inbox holds unfiled open to-dos")
    func inboxBasic() throws {
        let w = World()
        let a = w.todo()
        let b = w.todo()
        w.todo(start: .ready)
        w.todo(start: .later)
        w.todo(trashedAt: "2026-10-02T00:00:00Z")
        #expect(ids(Lists.inbox(w.e, ctx)) == [a.id, b.id])
    }

    @Test("inbox never contains project or area to-dos")
    func inboxContainers() {
        let w = World()
        let p = w.project()
        let area = w.area()
        w.todo(projectId: p.id)
        w.todo(areaId: area.id)
        #expect(Lists.inbox(w.e, ctx).isEmpty)
    }

    @Test("today shows started or due items including projects")
    func todayBasic() {
        let w = World()
        let started = w.todo(start: .ready, startDate: "2026-10-04")
        let overdueStart = w.todo(start: .ready, startDate: "2026-09-30")
        let dueToday = w.todo(start: .ready, deadline: "2026-10-04")
        let tonight = w.todo(start: .ready, startDate: "2026-10-04", tonight: true)
        let project = w.project(startDate: "2026-10-04")
        w.todo(start: .ready, startDate: "2026-10-05")
        w.todo(start: .ready)
        let got = Set(ids(Lists.today(w.e, ctx)))
        #expect(got == Set([started.id, overdueStart.id, dueToday.id, project.id, tonight.id]))
    }

    @Test("today sorts by todayOrder")
    func todayOrder() {
        let w = World()
        let a = w.todo(start: .ready, startDate: "2026-10-04")
        let b = w.todo(start: .ready, startDate: "2026-10-04")
        w.setTodayOrder(b.id, "a0")
        w.setTodayOrder(a.id, "a1")
        #expect(ids(Lists.today(w.e, ctx)) == [b.id, a.id])
    }

    @Test("today excludes Later project children")
    func todayLaterProject() {
        let w = World()
        let p = w.project(start: .later)
        w.todo(projectId: p.id, start: .ready, startDate: "2026-10-04")
        #expect(Lists.today(w.e, ctx).isEmpty)
    }

    @Test("today keep-visible until logged")
    func todayLogging() {
        let w = World()
        let done = w.todo(
            status: .completed,
            start: .ready,
            startDate: "2026-10-04",
            completedAt: "2026-10-04T10:00:00Z"
        )
        w.e.settings.moveToDone = .immediately
        #expect(Lists.today(w.e, ctx).isEmpty)

        w.e.settings.moveToDone = .daily
        #expect(ids(Lists.today(w.e, ctx)) == [done.id])
        #expect(Lists.today(w.e, Lists.Context(today: "2026-10-05", keepVisible: nil)).isEmpty)

        w.e.settings.moveToDone = .manually
        #expect(ids(Lists.today(w.e, ctx)) == [done.id])
        w.e.settings.lastMovedToDoneAt = "2026-10-04T11:00:00Z"
        #expect(Lists.today(w.e, ctx).isEmpty)
    }

    @Test("scheduled next 7 days then months")
    func scheduledGroups() {
        let w = World()
        let tomorrow = w.todo(start: .ready, startDate: "2026-10-05")
        let day7 = w.todo(start: .ready, startDate: "2026-10-11")
        let day8 = w.todo(start: .ready, startDate: "2026-10-12")
        let nov = w.todo(start: .ready, startDate: "2026-11-20")
        w.todo(start: .ready, startDate: "2026-10-04")
        let u = Lists.scheduled(w.e, ctx)
        #expect(u.days.map(\.date) == [
            "2026-10-05", "2026-10-06", "2026-10-07", "2026-10-08",
            "2026-10-09", "2026-10-10", "2026-10-11",
        ])
        #expect(ids(u.days[0].items) == [tomorrow.id])
        #expect(ids(u.days[6].items) == [day7.id])
        #expect(u.months.map(\.month) == ["2026-10", "2026-11"])
        #expect(ids(u.months[0].items) == [day8.id])
        #expect(ids(u.months[1].items) == [nov.id])
    }

    @Test("backlog groups loose then area then projects")
    func backlogGroups() {
        let w = World()
        let area = w.area()
        let inArea = w.project(areaId: area.id)
        let loneProject = w.project()
        let loose = w.todo(start: .ready)
        let areaTodo = w.todo(areaId: area.id, start: .ready)
        let p1 = w.todo(projectId: inArea.id, start: .ready)
        let p2 = w.todo(projectId: loneProject.id, start: .ready)
        w.todo(start: .ready, startDate: "2026-10-05")
        w.todo()
        let groups = Lists.backlog(w.e, ctx)
        #expect(groups.map(\.container).map { c -> String in
            switch c {
            case .none: "none"
            case .area: "area"
            case .project: "project"
            }
        } == ["none", "area", "project", "project"])
        #expect(groups.map { ids($0.todos) } == [
            [loose.id], [areaTodo.id], [p1.id], [p2.id],
        ])
    }

    @Test("backlog is empty when nothing is ready and undated")
    func backlogEmpty() {
        let w = World()
        w.todo()
        w.todo(start: .later)
        w.todo(start: .ready, startDate: "2026-10-05")
        #expect(Lists.backlog(w.e, ctx).isEmpty)
    }

    @Test("backlog skips closed projects and missing parents")
    func backlogClosedAndMissingParents() {
        let w = World()
        let closed = w.project(status: .completed, completedAt: "2026-10-03T00:00:00Z")
        w.todo(projectId: closed.id, start: .ready)
        let area = w.area()
        let missingProject = w.todo(projectId: "proj-missing", areaId: area.id, start: .ready)
        let missingArea = w.todo(areaId: "area-missing", start: .ready)
        let groups = Lists.backlog(w.e, ctx)
        #expect(groups.map { ids($0.todos) } == [[missingArea.id], [missingProject.id]])
        #expect(groups.map { containerKey($0.container) } == ["none", "a:\(area.id)"])
    }

    @Test("backlog keeps mixed loose and grouped items in order")
    func backlogMixedAndLargeGroup() {
        let w = World()
        let project = w.project()
        let seed = w.todo(title: "Seed", start: .ready)
        w.e.todos.removeValue(forKey: seed.id)
        let loose = w.addClonedTodos(count: 3, seed: seed, projectIds: [nil])
        let grouped = w.addClonedTodos(count: 40, seed: seed, projectIds: [project.id])
        let groups = Lists.backlog(w.e, ctx)
        #expect(groups.map { containerKey($0.container) } == ["none", "p:\(project.id)"])
        #expect(ids(groups[0].todos) == loose.map(\.id))
        #expect(ids(groups[1].todos) == grouped.map(\.id))
    }

    @Test("backlog follows moves between containers and undo")
    @MainActor
    func backlogMoveAndUndo() throws {
        final class Seq: @unchecked Sendable {
            private var n = 0
            func next() -> String {
                n += 1
                return String(format: "id-%04d", n)
            }
        }
        let seq = Seq()
        let store = EntityStore(clock: StoreClock(
            now: { Date(timeIntervalSince1970: 1_700_000_000) },
            newId: { seq.next() },
            hlc: HLC(device: "testdevice1") { 1_700_000_000_000 }
        ))
        let project = try store.run("Project") { d, env in
            try Commands.createProject(d, env, title: "Kitchen")
        }
        let todo = try store.run("Add") { d, env in
            try Commands.createTodo(d, env, .init(title: "Paint", placement: .ready))
        }
        let ctx = Lists.Context(today: When.toLocalDate(Date(timeIntervalSince1970: 1_700_000_000)), keepVisible: nil)
        #expect(Lists.backlog(store.entities, ctx).map { ids($0.todos) } == [[todo.id]])

        try store.run("Move") { d, env in
            try Commands.moveTodos(d, env, ids: [todo.id], target: .project(projectId: project.id))
        }
        let moved = Lists.backlog(store.entities, ctx)
        #expect(moved.map { containerKey($0.container) } == ["p:\(project.id)"])
        #expect(moved.map { ids($0.todos) } == [[todo.id]])

        _ = store.undo()
        let undone = Lists.backlog(store.entities, ctx)
        #expect(undone.map { containerKey($0.container) } == ["none"])
        #expect(undone.map { ids($0.todos) } == [[todo.id]])
    }

    @Test("backlog reorder stays inside the project group and undoes")
    @MainActor
    func backlogReorderAndUndo() throws {
        final class Seq: @unchecked Sendable {
            private var n = 0
            func next() -> String {
                n += 1
                return String(format: "id-%04d", n)
            }
        }
        let seq = Seq()
        let store = EntityStore(clock: StoreClock(
            now: { Date(timeIntervalSince1970: 1_700_000_000) },
            newId: { seq.next() },
            hlc: HLC(device: "testdevice1") { 1_700_000_000_000 }
        ))
        let project = try store.run("Project") { d, env in
            try Commands.createProject(d, env, title: "Kitchen")
        }
        let first = try store.run("Add") { d, env in
            try Commands.createTodo(
                d, env, .init(title: "first", placement: .project(projectId: project.id, headingId: nil))
            )
        }
        let last = try store.run("Add") { d, env in
            try Commands.createTodo(
                d, env, .init(title: "last", placement: .project(projectId: project.id, headingId: nil))
            )
        }
        let ctx = Lists.Context(today: When.toLocalDate(Date(timeIntervalSince1970: 1_700_000_000)), keepVisible: nil)
        let before = Lists.backlog(store.entities, ctx)
        #expect(before.map { ids($0.todos) } == [[first.id, last.id]])

        try store.run("Reorder") { d, env in
            try Commands.reorder(
                d, env, collection: .todos, id: last.id, field: .order,
                before: nil, after: first.id
            )
        }
        #expect(Lists.backlog(store.entities, ctx).map { ids($0.todos) } == [[last.id, first.id]])
        _ = store.undo()
        #expect(Lists.backlog(store.entities, ctx).map { ids($0.todos) } == [[first.id, last.id]])
    }

    private func containerKey(_ container: Lists.Container) -> String {
        switch container {
        case .none: "none"
        case .area(let area): "a:\(area.id)"
        case .project(let project): "p:\(project.id)"
        }
    }

    @Test("not now lists Later projects and loose Later to-dos")
    func notNowBasic() {
        let w = World()
        let p = w.project(start: .later)
        let t = w.todo(start: .later)
        w.todo(projectId: p.id, start: .later)
        let s = Lists.notNow(w.e, ctx)
        #expect(ids(s.projects) == [p.id])
        #expect(ids(s.todos) == [t.id])
    }

    @Test("trash lists directly trashed items")
    func trashBasic() {
        let w = World()
        let a = w.area(trashedAt: "2026-10-03T00:00:00Z")
        let t = w.todo(trashedAt: "2026-10-04T00:00:00Z")
        w.todo() // not trashed
        let tr = Lists.trash(w.e)
        #expect(ids(tr.areas) == [a.id])
        #expect(ids(tr.items) == [t.id])
    }

    @Test("sidebar counts open inbox/today/overdue")
    func counts() {
        let w = World()
        w.todo() // inbox
        w.todo(start: .ready, startDate: "2026-10-04")
        w.todo(start: .ready, deadline: "2026-10-01")
        let c = Lists.sidebarCounts(w.e, ctx)
        #expect(c.inbox == 1)
        #expect(c.today == 2)
        #expect(c.overdue == 1)
        #expect(c.inbox == Lists.openInboxCount(w.e, ctx))
        #expect(c.today == Lists.openTodayCount(w.e, ctx))
        let displayedToday = Lists.today(w.e, ctx).filter { $0.status == .open }
        #expect(c.today == displayedToday.count)
        #expect(c.overdue == displayedToday.filter { Lists.isOverdue($0, ctx) }.count)
        #expect(c.inbox == Lists.inbox(w.e, ctx).filter { $0.status == .open }.count)
    }

    @Test("scheduledOpenCount sums day, month, and waiting buckets")
    func scheduledOpenCount() {
        let w = World()
        w.todo(start: .ready, startDate: "2026-10-05")
        w.todo(start: .ready, startDate: "2026-10-12")
        w.todo(start: .ready, startDate: "2026-10-04") // Today — not Scheduled
        #expect(Lists.scheduledOpenCount(w.e, ctx) == 2)
        #expect(Lists.scheduledOpenCount(w.e, ctx) == displayedScheduledCount(w.e, ctx))
    }

    @Test("count-only selectors match the displayed list membership")
    func countOnlySelectorsMatchDisplayedLists() {
        let w = World()
        let kitchen = w.project(title: "Kitchen", startDate: "2026-10-04")
        w.todo() // Inbox
        w.todo(start: .ready, startDate: "2026-10-04")
        w.todo(start: .ready, deadline: "2026-10-01")
        w.todo(start: .ready, deadline: "2026-10-08")
        w.todo(start: .ready, startDate: "2026-10-05")
        w.todo(start: .ready, startDate: "2026-10-12")
        w.todo(projectId: kitchen.id, start: .inbox) // inherited ready
        let later = w.project(title: "Later", start: .later)
        w.todo(projectId: later.id, start: .later, startDate: "2026-10-06")
        w.todo(start: .later)
        w.todo(start: .ready)
        let closed = w.project(title: "Closed", status: .completed, completedAt: "2026-10-03T10:00:00.000Z")
        w.todo(projectId: closed.id, start: .ready)

        var template = w.todo(title: "Repeat", start: .ready)
        template.repeat = RepeatRule(
            freq: .day, every: 1, weekdays: nil, mode: .fixed,
            anchor: "2026-10-05", next: "2026-10-05", reminderTime: nil
        )
        w.e.todos[template.id] = template

        var waiting = w.todo(title: "Waiting", start: .ready)
        waiting.repeat = RepeatRule(
            freq: .day, every: 1, weekdays: nil, mode: .afterCompletion,
            anchor: "2026-10-01", next: nil, reminderTime: nil
        )
        w.e.todos[waiting.id] = waiting

        let area = w.area(title: "House", trashedAt: "2026-10-03T00:00:00.000Z")
        let nested = w.project(title: "Nested", areaId: area.id)
        w.todo(projectId: nested.id, start: .ready)
        w.todo(trashedAt: "2026-10-02T00:00:00.000Z")

        let done = w.todo(
            status: .completed,
            start: .ready,
            startDate: "2026-10-04",
            completedAt: "2026-10-04T10:00:00.000Z"
        )
        w.e.settings.moveToDone = .immediately

        assertCountOnlyMatchesDisplayed(w.e, ctx)

        let lingering = Lists.Context(today: ctx.today, keepVisible: [done.id])
        assertCountOnlyMatchesDisplayed(w.e, lingering)
        #expect(Lists.doneCount(w.e, lingering) != Lists.doneCount(w.e, ctx))
        #expect(Lists.openTodayCount(w.e, lingering) == Lists.openTodayCount(w.e, ctx))

        w.e.settings.moveToDone = .daily
        assertCountOnlyMatchesDisplayed(w.e, ctx)
        let nextDay = Lists.Context(today: "2026-10-05", keepVisible: nil)
        assertCountOnlyMatchesDisplayed(w.e, nextDay)

        w.e.settings.moveToDone = .manually
        w.e.settings.lastMovedToDoneAt = "2026-10-04T11:00:00.000Z"
        assertCountOnlyMatchesDisplayed(w.e, ctx)
    }

    private func displayedScheduledCount(_ e: Entities, _ ctx: Lists.Context) -> Int {
        let scheduled = Lists.scheduled(e, ctx)
        return scheduled.days.reduce(0) { $0 + $1.items.count }
            + scheduled.months.reduce(0) { $0 + $1.items.count }
            + scheduled.waiting.count
    }

    private func assertCountOnlyMatchesDisplayed(_ e: Entities, _ ctx: Lists.Context) {
        let scheduled = Lists.scheduled(e, ctx)
        #expect(Lists.scheduledOpenCount(e, ctx) == displayedScheduledCount(e, ctx))
        #expect(
            Lists.scheduledOpenCount(e, ctx)
                == scheduled.days.flatMap(\.items).count
                + scheduled.months.flatMap(\.items).count
                + scheduled.waiting.count
        )
        #expect(Lists.backlogOpenCount(e, ctx) == Lists.backlog(e, ctx).reduce(0) { $0 + $1.todos.count })
        let parked = Lists.notNow(e, ctx)
        #expect(Lists.notNowCount(e, ctx) == parked.todos.count + parked.projects.count)
        #expect(Lists.doneCount(e, ctx) == Lists.doneList(e, ctx).reduce(0) { $0 + $1.items.count })
        let trash = Lists.trash(e)
        #expect(Lists.trashCount(e) == trash.areas.count + trash.items.count)
        let counts = Lists.sidebarCounts(e, ctx)
        #expect(counts.inbox == Lists.inbox(e, ctx).filter { $0.status == .open }.count)
        let displayedToday = Lists.today(e, ctx).filter { $0.status == .open }
        #expect(counts.today == displayedToday.count)
        #expect(counts.overdue == displayedToday.filter { Lists.isOverdue($0, ctx) }.count)
    }

    @Test("projectView groups to-dos under headings")
    func projectViewGroups() {
        let w = World()
        let p = w.project()
        let h = w.heading(projectId: p.id)
        let loose = w.todo(projectId: p.id, start: .ready)
        let under = w.todo(projectId: p.id, headingId: h.id, start: .ready)
        let archived = w.heading(projectId: p.id, title: "Archived", archived: true)
        let archivedUnder = w.todo(projectId: p.id, headingId: archived.id, start: .ready)
        let v = Lists.projectView(w.e, p.id, ctx)
        #expect(ids(v?.todos ?? []) == [loose.id, archivedUnder.id])
        #expect(v?.headings.map { ids($0.todos) } == [[under.id]])
        #expect(v?.headings.map(\.heading.id) == [h.id])
    }

    @Test("projectProgress counts non-canceled project to-dos")
    func projectProgressCounts() {
        let w = World()
        let p = w.project()
        w.todo(projectId: p.id, status: .completed)
        w.todo(projectId: p.id, status: .open)
        w.todo(projectId: p.id, status: .canceled)
        w.todo(projectId: p.id, trashedAt: "2026-10-02T00:00:00Z")
        let prog = Lists.projectProgress(w.e, p.id)
        #expect(prog.done == 1)
        #expect(prog.total == 2)
    }

    @Test("areaView shows an area's open projects and loose to-dos")
    func areaViewGroups() {
        let w = World()
        let area = w.area()
        let p = w.project(areaId: area.id)
        let t = w.todo(areaId: area.id, start: .ready)
        w.todo(areaId: area.id, start: .later)
        w.todo(projectId: p.id, areaId: area.id, start: .ready)
        let v = Lists.areaView(w.e, area.id, ctx)
        #expect(ids(v?.projects ?? []) == [p.id])
        #expect(ids(v?.todos ?? []) == [t.id])
    }

    @Test("browseTree groups loose projects then areas with nested projects")
    func browseTreeGroups() {
        let w = World()
        let area = w.area()
        let nested = w.project(areaId: area.id)
        let loose = w.project()
        w.project(start: .later)
        w.project(areaId: area.id, status: .completed, completedAt: "2026-10-02T00:00:00Z")
        let empty = w.area(title: "Empty")
        let tree = Lists.browseTree(w.e)
        #expect(ids(tree.looseProjects) == [loose.id])
        #expect(ids(tree.areaGroups.map(\.area)) == [area.id, empty.id])
        #expect(ids(tree.areaGroups[0].projects) == [nested.id])
        #expect(tree.areaGroups[1].projects.isEmpty)
    }

    @Test("browseTree includes empty-title New List items")
    func browseTreeEmptyTitles() {
        let w = World()
        let area = w.area(title: "")
        let nested = w.project(title: "", areaId: area.id)
        let loose = w.project(title: "")
        let tree = Lists.browseTree(w.e)
        #expect(ids(tree.looseProjects) == [loose.id])
        #expect(ids(tree.areaGroups.map(\.area)) == [area.id])
        #expect(ids(tree.areaGroups[0].projects) == [nested.id])
    }

    @Test("browseTree omits a trashed area and does not promote its projects")
    func browseTreeTrashedArea() {
        let w = World()
        let area = w.area(trashedAt: "2026-10-03T00:00:00Z")
        w.project(areaId: area.id)
        let live = w.project()
        let tree = Lists.browseTree(w.e)
        #expect(ids(tree.looseProjects) == [live.id])
        #expect(tree.areaGroups.isEmpty)
    }
}
