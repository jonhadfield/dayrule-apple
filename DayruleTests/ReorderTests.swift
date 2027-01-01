import Foundation
import Testing
@testable import Dayrule

@Suite("Commands.reorder")
@MainActor
struct ReorderTests {
    private func fixedClock(ms: Int = 1_700_000_000_000) -> StoreClock {
        final class Counter: @unchecked Sendable {
            var n = 0
            func next() -> String {
                n += 1
                return String(format: "id-%04d", n)
            }
        }
        let counter = Counter()
        return StoreClock(
            now: { Date(timeIntervalSince1970: TimeInterval(ms) / 1000) },
            newId: { counter.next() },
            hlc: HLC(device: "testdevice1") { ms }
        )
    }

    @Test func reordersByRewritingOnlyMovedItem() throws {
        let store = EntityStore(clock: fixedClock())
        let a = try store.run("new") { d, env in
            try Commands.createTodo(d, env, .init(title: "a", placement: .inbox))
        }
        let b = try store.run("new") { d, env in
            try Commands.createTodo(d, env, .init(title: "b", placement: .inbox))
        }
        let c = try store.run("new") { d, env in
            try Commands.createTodo(d, env, .init(title: "c", placement: .inbox))
        }
        let beforeA = store.entities.todos[a.id]
        let beforeB = store.entities.todos[b.id]

        try store.run("reorder") { d, env in
            try Commands.reorder(
                d,
                env,
                collection: .todos,
                id: c.id,
                field: .order,
                before: a.id,
                after: b.id
            )
        }

        let ctx = Lists.Context(today: When.toLocalDate(Date(timeIntervalSince1970: 1_700_000_000)), keepVisible: nil)
        #expect(Lists.inbox(store.entities, ctx).map(\.title) == ["a", "c", "b"])
        #expect(store.entities.todos[a.id] == beforeA)
        #expect(store.entities.todos[b.id] == beforeB)
        #expect(store.entities.todos[c.id]?.order != c.order)
    }

    @Test func sendToTopRewritesOnlyTheMovedItem() throws {
        let store = EntityStore(clock: fixedClock())
        let a = try store.run("new") { d, env in
            try Commands.createTodo(d, env, .init(title: "a", placement: .inbox))
        }
        let b = try store.run("new") { d, env in
            try Commands.createTodo(d, env, .init(title: "b", placement: .inbox))
        }
        let c = try store.run("new") { d, env in
            try Commands.createTodo(d, env, .init(title: "c", placement: .inbox))
        }
        let ctx = Lists.Context(today: When.toLocalDate(Date(timeIntervalSince1970: 1_700_000_000)), keepVisible: nil)
        let peers = Lists.inbox(store.entities, ctx).map(\.id)
        let neighbours = try #require(ListReorder.neighbours(peers: peers, id: c.id, to: .top))

        try store.run("reorder") { d, env in
            try Commands.reorder(
                d,
                env,
                collection: .todos,
                id: c.id,
                field: .order,
                before: neighbours.before,
                after: neighbours.after
            )
        }

        #expect(Lists.inbox(store.entities, ctx).map(\.title) == ["c", "a", "b"])
        #expect(store.entities.todos[a.id]?.order == a.order)
        #expect(store.entities.todos[b.id]?.order == b.order)
    }

    @Test func backlogSendToTopStaysInsideTheProjectGroup() throws {
        let store = EntityStore(clock: fixedClock())
        let loose = try store.run("new") { d, env in
            try Commands.createTodo(d, env, .init(title: "loose", placement: .ready))
        }
        let project = try store.run("project") { d, env in
            try Commands.createProject(d, env, title: "Kitchen")
        }
        let first = try store.run("new") { d, env in
            try Commands.createTodo(
                d,
                env,
                .init(title: "first", placement: .project(projectId: project.id, headingId: nil))
            )
        }
        let last = try store.run("new") { d, env in
            try Commands.createTodo(
                d,
                env,
                .init(title: "last", placement: .project(projectId: project.id, headingId: nil))
            )
        }
        let ctx = Lists.Context(today: When.toLocalDate(Date(timeIntervalSince1970: 1_700_000_000)), keepVisible: nil)
        let groups = Lists.backlog(store.entities, ctx).map { $0.todos.map(\.id) }
        let peers = ListReorder.peers(containing: last.id, in: groups)
        let neighbours = try #require(ListReorder.neighbours(peers: peers, id: last.id, to: .top))

        try store.run("reorder") { d, env in
            try Commands.reorder(
                d,
                env,
                collection: .todos,
                id: last.id,
                field: .order,
                before: neighbours.before,
                after: neighbours.after
            )
        }

        let after = Lists.backlog(store.entities, ctx)
        #expect(after.map { $0.todos.map(\.title) } == [["loose"], ["last", "first"]])
        #expect(store.entities.todos[loose.id]?.order == loose.order)
        #expect(store.entities.todos[first.id]?.order == first.order)
    }

    @Test func dropOnlyReordersTodosWithinTheTargetHeading() throws {
        let store = EntityStore(clock: fixedClock())
        let project = try store.run("project") { d, env in
            try Commands.createProject(d, env, title: "Kitchen")
        }
        let headings = try ["Materials", "Tools"].map { title in
            try store.run("heading") { d, env in
                try Commands.createHeading(d, env, projectId: project.id, title: title)
            }
        }
        func add(_ title: String, heading: Heading?) throws -> Todo {
            try store.run("new") { d, env in
                try Commands.createTodo(d, env, .init(
                    title: title, placement: .project(projectId: project.id, headingId: heading?.id)
                ))
            }
        }
        let loose = try add("Plan", heading: nil)
        let wood = try add("Wood", heading: headings[0])
        let paint = try add("Paint", heading: headings[0])
        let saw = try add("Saw", heading: headings[1])
        let ctx = Lists.Context(today: When.toLocalDate(Date(timeIntervalSince1970: 1_700_000_000)), keepVisible: nil)
        let view = try #require(Lists.projectView(store.entities, project.id, ctx))
        let group = try #require(view.headings.first { $0.heading.id == headings[0].id })
        let peers = group.todos.map(\.id)
        #expect(peers == [wood.id, paint.id])
        for outsider in [saw, loose] {
            #expect(ListReorder.neighbours(peers: peers, dragging: outsider.id, onto: wood.id) == nil)
        }
        let drop = try #require(ListReorder.neighbours(peers: peers, dragging: paint.id, onto: wood.id))
        try store.run("reorder") { d, env in
            try Commands.reorder(
                d, env, collection: .todos, id: paint.id, field: .order,
                before: drop.before, after: drop.after
            )
        }
        let updated = try #require(Lists.projectView(store.entities, project.id, ctx))
        #expect(updated.todos.map(\.id) == [loose.id])
        #expect(updated.headings.map { $0.todos.map(\.id) } == [[paint.id, wood.id], [saw.id]])
    }

    @Test func backlogDropStaysInsideTheProjectGroup() throws {
        let store = EntityStore(clock: fixedClock())
        _ = try store.run("new") { d, env in
            try Commands.createTodo(d, env, .init(title: "loose", placement: .ready))
        }
        let project = try store.run("project") { d, env in
            try Commands.createProject(d, env, title: "Kitchen")
        }
        let first = try store.run("new") { d, env in
            try Commands.createTodo(
                d,
                env,
                .init(title: "first", placement: .project(projectId: project.id, headingId: nil))
            )
        }
        let last = try store.run("new") { d, env in
            try Commands.createTodo(
                d,
                env,
                .init(title: "last", placement: .project(projectId: project.id, headingId: nil))
            )
        }
        let ctx = Lists.Context(today: When.toLocalDate(Date(timeIntervalSince1970: 1_700_000_000)), keepVisible: nil)
        let groups = Lists.backlog(store.entities, ctx).map { $0.todos.map(\.id) }
        let peers = ListReorder.peers(containing: last.id, in: groups)
        let neighbours = try #require(
            ListReorder.neighbours(peers: peers, dragging: last.id, onto: first.id)
        )

        try store.run("reorder") { d, env in
            try Commands.reorder(
                d,
                env,
                collection: .todos,
                id: last.id,
                field: .order,
                before: neighbours.before,
                after: neighbours.after
            )
        }

        #expect(Lists.backlog(store.entities, ctx).map { $0.todos.map(\.title) } == [["loose"], ["last", "first"]])
    }
}
