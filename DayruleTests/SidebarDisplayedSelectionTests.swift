import Testing
@testable import Dayrule

@Suite("Sidebar displayed selection")
struct SidebarDisplayedSelectionTests {
    @Test("an open project owns the highlight and leaves the previous list unmarked")
    func projectOwnsHighlight() {
        let got = SidebarDisplayedSelection.resolve(
            selectedList: .inbox,
            orgPath: [.project("kitchen")],
            visibleAreaIDs: [],
            visibleProjectIDs: ["kitchen"]
        )
        #expect(got == .project("kitchen"))
    }

    @Test("opening an area then a project moves the highlight to the project")
    func nestedProjectOwnsHighlight() {
        let got = SidebarDisplayedSelection.resolve(
            selectedList: .backlog,
            orgPath: [.area("home"), .project("kitchen")],
            visibleAreaIDs: ["home"],
            visibleProjectIDs: ["kitchen"]
        )
        #expect(got == .project("kitchen"))
    }

    @Test("Back from a project restores the area highlight")
    func backRestoresArea() {
        let got = SidebarDisplayedSelection.resolve(
            selectedList: .backlog,
            orgPath: [.area("home")],
            visibleAreaIDs: ["home"],
            visibleProjectIDs: ["kitchen"]
        )
        #expect(got == .area("home"))
    }

    @Test("Back from an area restores the previous list")
    func backRestoresList() {
        let got = SidebarDisplayedSelection.resolve(
            selectedList: .backlog,
            orgPath: [],
            visibleAreaIDs: ["home"],
            visibleProjectIDs: ["kitchen"]
        )
        #expect(got == .list(.backlog))
    }

    @Test("a missing open destination leaves the previous list unmarked")
    func missingDestinationUnmarked() {
        let got = SidebarDisplayedSelection.resolve(
            selectedList: .inbox,
            orgPath: [.project("gone")],
            visibleAreaIDs: [],
            visibleProjectIDs: ["kitchen"]
        )
        #expect(got == .unmarked)
    }

    @Test("arrow keys walk lists, then projects, then areas")
    func keyboardWalksVisibleDestinations() {
        let rows = SidebarDisplayedSelection.destinations(
            lists: [.inbox, .today, .scheduled],
            looseProjectIDs: ["kitchen"],
            areaGroups: [(areaID: "home", projectIDs: ["garden"])]
        )
        #expect(
            SidebarDisplayedSelection.list(.inbox).moved(by: 1, in: rows, fallbackList: .inbox)
                == .list(.today)
        )
        #expect(
            SidebarDisplayedSelection.list(.scheduled).moved(by: 1, in: rows, fallbackList: .inbox)
                == .project("kitchen")
        )
        #expect(
            SidebarDisplayedSelection.project("kitchen").moved(by: 1, in: rows, fallbackList: .inbox)
                == .area("home")
        )
        #expect(
            SidebarDisplayedSelection.area("home").moved(by: 1, in: rows, fallbackList: .inbox)
                == .project("garden")
        )
        #expect(
            SidebarDisplayedSelection.list(.inbox).moved(by: -1, in: rows, fallbackList: .inbox)
                == nil
        )
        #expect(
            SidebarDisplayedSelection.unmarked.moved(by: 1, in: rows, fallbackList: .today)
                == .list(.scheduled)
        )
    }
}
