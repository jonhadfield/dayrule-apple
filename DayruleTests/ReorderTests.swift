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
