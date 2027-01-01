import Darwin
import Foundation
import Testing
@testable import Dayrule

/// Reproduces the Backlog distribution experiment from the performance plan.
/// Timings are printed for local comparison. CI keeps the existing soft
/// ceilings in `PerformanceBudgetTests` and does not gate on these medians.
@Suite("Backlog distribution")
struct BacklogMeasureTests {
    private let today = "2026-12-30"
    private var ctx: Lists.Context { Lists.Context(today: today, keepVisible: nil) }

    enum Distribution: String, CaseIterable {
        case spread
        case oneProject
    }

    @Test("distribution fixtures return every ready undated to-do", arguments: [300, 750, 1500], Distribution.allCases)
    func fixtureMembership(count: Int, distribution: Distribution) {
        let fixture = makeFixture(todoCount: count, distribution: distribution)
        let groups = Lists.backlog(fixture.entities, ctx)
        let returned = groups.reduce(0) { $0 + $1.todos.count }
        #expect(returned == count)
        #expect(Set(groups.flatMap(\.todos).map(\.id)) == fixture.ids)
        switch distribution {
        case .spread:
            #expect(groups.count == 30)
            #expect(groups.allSatisfy { $0.todos.count == count / 30 })
        case .oneProject:
            #expect(groups.count == 1)
            #expect(groups[0].todos.count == count)
        }
        for group in groups {
            let ordered = group.todos.map(\.id)
            let expected = group.todos.sorted {
                let c = Order.compareKeys($0.order, $1.order)
                if c != 0 { return c < 0 }
                return Order.compareKeys($0.id, $1.id) < 0
            }.map(\.id)
            #expect(ordered == expected)
        }
    }

    @Test("copying and in-place grouping return the same ordered Backlog")
    func pairedImplementationsMatch() {
        for count in [300, 750, 1500] {
            for distribution in Distribution.allCases {
                let fixture = makeFixture(todoCount: count, distribution: distribution)
                let current = Lists.backlog(fixture.entities, ctx)
                let copying = groupBacklog(fixture.entities, ctx, inPlace: false)
                let inPlace = groupBacklog(fixture.entities, ctx, inPlace: true)
                #expect(snapshot(current) == snapshot(copying))
                #expect(snapshot(current) == snapshot(inPlace))
            }
        }
    }

    @Test("Backlog distribution experiment prints paired medians")
    func distributionExperiment() {
        for count in [300, 750, 1500] {
            for distribution in Distribution.allCases {
                let fixture = makeFixture(todoCount: count, distribution: distribution)
                let current = measure(label: "current") {
                    Lists.backlog(fixture.entities, ctx)
                }
                let copying = measure(label: "copying") {
                    groupBacklog(fixture.entities, ctx, inPlace: false)
                }
                let inPlace = measure(label: "inplace") {
                    groupBacklog(fixture.entities, ctx, inPlace: true)
                }
                #expect(current.count == count)
                #expect(copying.count == count)
                #expect(inPlace.count == count)
                print(
                    "BACKLOG_MEASURE count=\(count) dist=\(distribution.rawValue) current_ms=\(fmt(current.medianMs)) copying_ms=\(fmt(copying.medianMs)) inplace_ms=\(fmt(inPlace.medianMs)) samples=9"
                )
            }
        }
    }

    @Test("one-project Backlog records heap use around grouping")
    func allocationSnapshot() {
        for count in [750, 1500] {
            let fixture = makeFixture(todoCount: count, distribution: .oneProject)
            let copying = peakHeapDuringGrouping(fixture.entities, ctx, inPlace: false)
            let inPlace = peakHeapDuringGrouping(fixture.entities, ctx, inPlace: true)
            #expect(copying.count == count)
            #expect(inPlace.count == count)
            print(
                "BACKLOG_ALLOC count=\(count) copying_peak_delta=\(copying.peakDelta) inplace_peak_delta=\(inPlace.peakDelta) copying_buffer_moves=\(copying.bufferMoves) inplace_buffer_moves=\(inPlace.bufferMoves)"
            )
            #expect(copying.bufferMoves > inPlace.bufferMoves * 4)
        }
    }

    private struct Fixture {
        var entities: Entities
        var ids: Set<ID>
    }

    private func makeFixture(todoCount: Int, distribution: Distribution) -> Fixture {
        let world = World()
        let projects = (0..<30).map { world.project(title: "Project \($0)", start: .ready) }
        let seed = Todo(
            id: "seed",
            createdAt: "2026-10-01T09:00:00.000Z",
            updatedAt: "2026-10-01T09:00:00.000Z",
            clock: nil,
            title: "Ready",
            notes: "Check drawer measurements and material availability",
            projectId: nil,
            headingId: nil,
            areaId: nil,
            status: .open,
            start: .ready,
            startDate: nil,
            tonight: false,
            deadline: nil,
            tagIds: [],
            order: "a0",
            todayOrder: nil,
            completedAt: nil,
            trashedAt: nil,
            reminderAt: nil,
            repeat: nil,
            repeatTemplateId: nil
        )
        let projectIds: [ID?]
        switch distribution {
        case .spread:
            projectIds = projects.map(\.id)
        case .oneProject:
            projectIds = [projects[0].id]
        }
        let todos = world.addClonedTodos(count: todoCount, seed: seed, projectIds: projectIds)
        return Fixture(entities: world.e, ids: Set(todos.map(\.id)))
    }

    private struct Snapshot: Equatable {
        var containers: [String]
        var todoIds: [[ID]]
    }

    private func snapshot(_ groups: [Lists.Group]) -> Snapshot {
        Snapshot(
            containers: groups.map { group in
                switch group.container {
                case .none: "none"
                case .area(let area): "a:\(area.id)"
                case .project(let project): "p:\(project.id)"
                }
            },
            todoIds: groups.map { $0.todos.map(\.id) }
        )
    }

    private struct Measurement {
        var medianMs: Double
        var count: Int
    }

    private func measure(label: String, _ body: () -> [Lists.Group]) -> Measurement {
        _ = label
        let warm = body()
        let warmCount = warm.reduce(0) { $0 + $1.todos.count }
        var samples: [Double] = []
        samples.reserveCapacity(9)
        var lastCount = warmCount
        let clock = ContinuousClock()
        for _ in 0..<9 {
            let started = clock.now
            let groups = body()
            let elapsed = clock.now - started
            lastCount = groups.reduce(0) { $0 + $1.todos.count }
            samples.append(milliseconds(elapsed))
        }
        samples.sort()
        return Measurement(medianMs: samples[samples.count / 2], count: lastCount)
    }

    private func milliseconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) * 1_000 + Double(components.attoseconds) / 1e15
    }

    private func fmt(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    private struct HeapSample {
        var sizeInUse: Int
        var blocksInUse: Int
    }

    private struct PeakHeap {
        var count: Int
        var peakDelta: Int
        var bufferMoves: Int
    }

    private func heapSample() -> HeapSample {
        var stats = malloc_statistics_t()
        malloc_zone_statistics(malloc_default_zone(), &stats)
        return HeapSample(sizeInUse: Int(stats.size_in_use), blocksInUse: Int(stats.blocks_in_use))
    }

    /// Sample heap while grouping one large project. Copy-on-write append
    /// keeps the previous buffer alive until the dictionary write, so peak
    /// use rises with the growing array.
    private func peakHeapDuringGrouping(
        _ e: Entities,
        _ ctx: Lists.Context,
        inPlace: Bool
    ) -> PeakHeap {
        let baseline = heapSample()
        var peakSize = baseline.sizeInUse
        var groups: [String: Lists.Group] = [:]
        var appended = 0
        var bufferMoves = 0
        for t in e.todos.values {
            guard Lists.isVisible(e, .todo(t), ctx),
                  Lists.effectiveStart(e, .todo(t)) == .ready,
                  t.startDate == nil || t.startDate! <= ctx.today
            else { continue }
            let project = Lists.projectOf(e, t)
            if let project, project.status != .open { continue }
            let area = t.areaId.flatMap { e.areas[$0] }
            let key = project.map { "p:\($0.id)" } ?? area.map { "a:\($0.id)" } ?? "none"
            let container: Lists.Container = {
                if let project { return .project(project) }
                if let area { return .area(area) }
                return .none
            }()
            if inPlace {
                let before = groups[key]?.todos.withUnsafeBufferPointer { $0.baseAddress }
                groups[key, default: Lists.Group(container: container, todos: [])].todos.append(t)
                let after = groups[key]?.todos.withUnsafeBufferPointer { $0.baseAddress }
                if before != after { bufferMoves += 1 }
            } else {
                var group = groups[key] ?? Lists.Group(container: container, todos: [])
                let before = group.todos.withUnsafeBufferPointer { $0.baseAddress }
                group.todos.append(t)
                let after = group.todos.withUnsafeBufferPointer { $0.baseAddress }
                if before != after { bufferMoves += 1 }
                appended += 1
                if appended % 50 == 0 {
                    peakSize = max(peakSize, heapSample().sizeInUse)
                }
                groups[key] = group
                continue
            }
            appended += 1
            if appended % 50 == 0 {
                peakSize = max(peakSize, heapSample().sizeInUse)
            }
        }
        return PeakHeap(
            count: appended,
            peakDelta: peakSize - baseline.sizeInUse,
            bufferMoves: bufferMoves
        )
    }

    /// Local grouping used only to compare copy-out mutation with in-place append.
    private func groupBacklog(_ e: Entities, _ ctx: Lists.Context, inPlace: Bool) -> [Lists.Group] {
        var groups: [String: Lists.Group] = [:]
        for t in e.todos.values {
            guard Lists.isVisible(e, .todo(t), ctx),
                  Lists.effectiveStart(e, .todo(t)) == .ready,
                  t.startDate == nil || t.startDate! <= ctx.today
            else { continue }
            let project = Lists.projectOf(e, t)
            if let project, project.status != .open { continue }
            let area = t.areaId.flatMap { e.areas[$0] }
            let key = project.map { "p:\($0.id)" } ?? area.map { "a:\($0.id)" } ?? "none"
            let container: Lists.Container = {
                if let project { return .project(project) }
                if let area { return .area(area) }
                return .none
            }()
            if inPlace {
                groups[key, default: Lists.Group(container: container, todos: [])].todos.append(t)
            } else {
                var group = groups[key] ?? Lists.Group(container: container, todos: [])
                group.todos.append(t)
                groups[key] = group
            }
        }

        func rank(_ g: Lists.Group) -> (Int, String, String) {
            switch g.container {
            case .none: return (0, "", "")
            case .area(let a): return (1, a.order, "")
            case .project(let p):
                let area = p.areaId.flatMap { e.areas[$0] }
                return (area != nil ? 1 : 2, area?.order ?? "", p.order)
            }
        }

        return groups.values
            .map { Lists.Group(container: $0.container, todos: $0.todos.sorted {
                let c = Order.compareKeys($0.order, $1.order)
                if c != 0 { return c < 0 }
                return Order.compareKeys($0.id, $1.id) < 0
            }) }
            .sorted {
                let ra = rank($0), rb = rank($1)
                if ra.0 != rb.0 { return ra.0 < rb.0 }
                let c1 = Order.compareKeys(ra.1, rb.1)
                if c1 != 0 { return c1 < 0 }
                return Order.compareKeys(ra.2, rb.2) < 0
            }
    }
}
