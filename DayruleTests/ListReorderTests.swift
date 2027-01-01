import Foundation
import Testing
@testable import Dayrule

@Suite("ListReorder")
struct ListReorderTests {
    @Test("arrayMove matches dnd-kit (swap with next)")
    func arrayMoveSwapNext() {
        #expect(ListReorder.arrayMove(["a", "b", "c"], from: 0, to: 1) == ["b", "a", "c"])
        #expect(ListReorder.arrayMove(["a", "b", "c"], from: 2, to: 0) == ["c", "a", "b"])
    }

    @Test("drop onto neighbour yields before/after for Commands.reorder")
    func dropNeighbours() {
        let peers = ["a", "b", "c"]
        let down = ListReorder.neighbours(peers: peers, dragging: "a", onto: "b")
        #expect(down?.before == "b")
        #expect(down?.after == "c")
        let up = ListReorder.neighbours(peers: peers, dragging: "c", onto: "a")
        #expect(up?.before == nil)
        #expect(up?.after == "a")
    }

    @Test("A cancelled or invalid drop has no reorder destination")
    func invalidDrops() {
        let peers = ["a", "b"]
        #expect(ListReorder.neighbours(peers: peers, dragging: "a", onto: "a") == nil)
        #expect(ListReorder.neighbours(peers: peers, dragging: "a", onto: "outside") == nil)
        #expect(ListReorder.neighbours(peers: peers, dragging: "removed", onto: "b") == nil)
    }

    @Test("VoiceOver moves one row at a time using the latest order and stops at each edge")
    @MainActor
    func voiceOverMoves() throws {
        var peers = ["a", "b", "c"]
        var moves: [[String]] = []
        let actions = ListReorder.moveActions(id: "b", peers: { peers }) { before, after in
            moves.append([before ?? "-", after ?? "-"])
        }
        let up = try #require(actions.first { $0.name == "Move up" })
        let down = try #require(actions.first { $0.name == "Move down" })
        up.action()
        #expect(moves == [["-", "a"]])
        peers = ["b", "a", "c"]
        up.action()
        #expect(moves.count == 1)
        down.action()
        #expect(moves.last == ["a", "c"])
        peers = ["a", "b", "c"]
        down.action()
        #expect(moves.last == ["c", "-"])
        peers = ["a", "c", "b"]
        down.action()
        peers = ["a", "c"]
        up.action()
        #expect(moves.count == 3)
    }

    @Test("reorder destination moves to the target index or the end")
    func reorderDestination() {
        let peers = ["a", "b", "c"]
        #expect(ListReorder.neighbours(peers: peers, dragging: "a", before: "b", atEnd: false) == nil)
        let beforeLast = ListReorder.neighbours(peers: peers, dragging: "a", before: "c", atEnd: false)
        #expect(beforeLast?.before == "b")
        #expect(beforeLast?.after == "c")
        let upward = ListReorder.neighbours(peers: peers, dragging: "c", before: "a", atEnd: false)
        #expect(upward?.before == nil)
        #expect(upward?.after == "a")
        let toEnd = ListReorder.neighbours(peers: peers, dragging: "a", before: nil, atEnd: true)
        #expect(toEnd?.before == "c")
        #expect(toEnd?.after == nil)
        #expect(ListReorder.neighbours(peers: peers, dragging: "a", before: "a", atEnd: false) == nil)
    }

    @Test("onMove destination maps like SwiftUI List")
    func onMoveNeighbours() {
        let peers = ["a", "b", "c"]
        // Move a down one step: SwiftUI destination = 2
        let moved = ListReorder.neighbours(
            peers: peers,
            source: IndexSet(integer: 0),
            destination: 2
        )
        #expect(moved?.id == "a")
        #expect(moved?.before == "b")
        #expect(moved?.after == "c")
    }

    @Test("send to top or bottom uses the remaining first or last neighbour")
    func sendToEdge() {
        let peers = ["a", "b", "c", "d"]
        let top = ListReorder.neighbours(peers: peers, id: "c", to: .top)
        #expect(top?.before == nil)
        #expect(top?.after == "a")
        let bottom = ListReorder.neighbours(peers: peers, id: "b", to: .bottom)
        #expect(bottom?.before == "d")
        #expect(bottom?.after == nil)
        #expect(ListReorder.neighbours(peers: peers, id: "a", to: .top) == nil)
        #expect(ListReorder.neighbours(peers: peers, id: "d", to: .bottom) == nil)
        #expect(ListReorder.neighbours(peers: ["a"], id: "a", to: .top) == nil)
        #expect(ListReorder.neighbours(peers: peers, id: "z", to: .top) == nil)
    }

    @Test("Backlog send peers stay inside the item's container group")
    func backlogSendPeersStayInGroup() {
        let groups = [["loose-a", "loose-b"], ["proj-a", "proj-b", "proj-c"]]
        let peers = ListReorder.peers(containing: "proj-c", in: groups)
        #expect(peers == ["proj-a", "proj-b", "proj-c"])
        let top = ListReorder.neighbours(peers: peers, id: "proj-c", to: .top)
        #expect(top?.before == nil)
        #expect(top?.after == "proj-a")
        let bottom = ListReorder.neighbours(
            peers: ListReorder.peers(containing: "loose-a", in: groups),
            id: "loose-a",
            to: .bottom
        )
        #expect(bottom?.before == "loose-b")
        #expect(bottom?.after == nil)
        #expect(ListReorder.peers(containing: "missing", in: groups).isEmpty)
        let projectPeers = ListReorder.peers(containing: "proj-b", in: groups)
        #expect(ListReorder.neighbours(peers: projectPeers, dragging: "proj-b", onto: "loose-a") == nil)
        let moved = ListReorder.neighbours(
            peers: projectPeers,
            source: IndexSet(integer: 1),
            destination: 0
        )
        #expect(moved?.id == "proj-b")
        #expect(moved?.before == nil)
        #expect(moved?.after == "proj-a")
    }

    @Test("allowsDrag excludes Done Trash Scheduled")
    func allowsDrag() {
        #expect(ListReorder.allowsDrag(in: .inbox))
        #expect(ListReorder.allowsDrag(in: .today))
        #expect(!ListReorder.allowsDrag(in: .done))
        #expect(!ListReorder.allowsDrag(in: .trash))
        #expect(!ListReorder.allowsDrag(in: .scheduled))
        #expect(ListReorder.orderField(for: .today) == .todayOrder)
        #expect(ListReorder.orderField(for: .inbox) == .order)
    }
}
