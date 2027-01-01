import XCTest
#if os(macOS)
import AppKit
#endif

final class DayruleUITests: XCTestCase {
    @MainActor
    func testLaunchShowsBrand() throws {
        let app = launchLockedGate()
        assertGateBrand(app)
    }

    /// Smoke audit on the locked gate (PLAN §14.1 M3).
    @MainActor
    func testGateAccessibilityAudit() throws {
        let app = launchLockedGate()
        assertGateBrand(app)
        #if os(macOS)
        let window = app.windows.firstMatch.frame
        let touchBarFrames = Set(app.touchBars.firstMatch.descendants(matching: .any)
            .allElementsBoundByIndex.map { NSStringFromRect($0.frame) })
        try app.performAccessibilityAudit { issue in
            Self.isPlatformOwned(issue, window: window, touchBarFrames: touchBarFrames)
        }
        #else
        try app.performAccessibilityAudit()
        #endif
    }

    /// Unlocked Inbox audit via Debug empty vault (`DAYRULE_UI_TEST_UNLOCKED`).
    @MainActor
    func testUnlockedInboxAccessibilityAudit() throws {
        #if !DEBUG
        throw XCTSkip("DAYRULE_UI_TEST_UNLOCKED is Debug-only")
        #else
        let app = launchUnlockedVault()

        let addField = app.textFields["list.addField"]
        let inbox = app.descendants(matching: .any)["list.sidebar.inbox"]
        XCTAssertTrue(
            addField.waitForExistence(timeout: 30) || inbox.waitForExistence(timeout: 30),
            "empty unlocked Inbox should appear"
        )
        // Unlocked vault focuses Add. On iPad the software keyboard covers the
        // sidebar footer and the vision auditor then reports New List at the
        // wrong frame. Dismiss it so the Inbox chrome is what gets audited.
        dismissKeyboardIfNeeded(in: app)

        #if os(macOS)
        let window = app.windows.firstMatch.frame
        let touchBarFrames = Set(app.touchBars.firstMatch.descendants(matching: .any)
            .allElementsBoundByIndex.map { NSStringFromRect($0.frame) })
        try app.performAccessibilityAudit { issue in
            Self.isPlatformOwned(issue, window: window, touchBarFrames: touchBarFrames)
        }
        #else
        // Decision 66 polish: text-clipped and fully unsupported Dynamic Type
        // must fail. Apple’s auditor still reports “partially unsupported” on
        // the paper phone tab bar and Fraunces page title (Font.custom +
        // relativeTo) even with text styles — ignore only that residual.
        let phoneTabTitles: Set<String> = ["Inbox", "Today", "Scheduled", "Browse"]
        try app.performAccessibilityAudit { issue in
            guard issue.auditType == .dynamicType else { return false }
            guard issue.compactDescription.localizedCaseInsensitiveContains("partially") else {
                return false
            }
            let label = issue.element?.label ?? ""
            return phoneTabTitles.contains(label) || label.isEmpty
        }
        #endif
        #endif
    }

    /// When sheet dismisses without losing the triggering to-do (focus restore
    /// wiring). VoiceOver `hasFocus` is not reliable in XCTest without VO on.
    @MainActor
    func testWhenSheetDismissKeepsTodoRow() throws {
        #if !DEBUG
        throw XCTSkip("DAYRULE_UI_TEST_UNLOCKED is Debug-only")
        #else
        let app = launchUnlockedVault()

        let addField = app.textFields["list.addField"]
        XCTAssertTrue(addField.waitForExistence(timeout: 30), "empty unlocked Inbox should appear")

        let title = "When restore probe"
        Self.focusAndType(addField, title)
        submitAdd(in: app, field: addField)

        let row = todoRow(in: app, title: title)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "added to-do should appear")

        try openWhenSheet(for: row, in: app)

        let cancel = app.buttons["when.cancel"].firstMatch
        let cancelTitle = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(
            cancel.waitForExistence(timeout: 5) || cancelTitle.waitForExistence(timeout: 5),
            "When sheet should present"
        )
        if cancel.exists {
            cancel.tap()
        } else {
            cancelTitle.tap()
        }

        XCTAssertTrue(
            row.waitForExistence(timeout: 5),
            "to-do row should remain after When dismiss (restore target)"
        )
        #endif
    }

    /// Sidebar rows should announce the list title, not the decorative symbol.
    @MainActor
    func testSidebarTodayUsesListTitle() throws {
        #if !DEBUG
        throw XCTSkip("DAYRULE_UI_TEST_UNLOCKED is Debug-only")
        #else
        let app = launchUnlockedVault()
        dismissKeyboardIfNeeded(in: app)
        revealSidebarIfNeeded(in: app)
        let today = app.descendants(matching: .any)["list.sidebar.today"]
        guard today.waitForExistence(timeout: 8) else {
            throw XCTSkip("Sidebar is hidden on this layout")
        }
        XCTAssertEqual(today.label, "Today")
        XCTAssertFalse(today.label.localizedCaseInsensitiveContains("Brightness"))
        #endif
    }

    /// Save must commit typed Deadline text, not the calendar seed.
    @MainActor
    func testDeadlineSaveUsesTypedTomorrow() throws {
        #if !DEBUG
        throw XCTSkip("DAYRULE_UI_TEST_UNLOCKED is Debug-only")
        #else
        let app = launchUnlockedVault()
        let addField = app.textFields["list.addField"]
        XCTAssertTrue(addField.waitForExistence(timeout: 30), "empty unlocked Inbox should appear")

        let title = "Deadline typed probe"
        Self.focusAndType(addField, title)
        submitAdd(in: app, field: addField)

        let row = todoRow(in: app, title: title)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "added to-do should appear")
        dismissKeyboardIfNeeded(in: app)

        try openDeadlineSheet(for: row, in: app)
        let field = app.textFields["deadline.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Deadline field")
        Self.focusAndType(field, "tomorrow")

        let save = app.buttons["deadline.useCalendar"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "Deadline Save")
        activate(save)
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "Deadline sheet should dismiss")

        try openDeadlineSheet(for: row, in: app)
        let current = app.descendants(matching: .any)["deadline.current"]
        XCTAssertTrue(current.waitForExistence(timeout: 5), "saved deadline should reappear")
        let shown = [current.label, current.value as? String].compactMap { $0 }.joined(separator: " ")
        XCTAssertTrue(
            shown.localizedCaseInsensitiveContains("Tomorrow"),
            "typed tomorrow should be the stored deadline, got \(shown)"
        )
        #endif
    }

    /// Undo notice must leave Add tappable so capture can continue.
    @MainActor
    func testNoticeLeavesAddReachable() throws {
        #if !DEBUG
        throw XCTSkip("DAYRULE_UI_TEST_UNLOCKED is Debug-only")
        #else
        let app = launchUnlockedVault()
        let addField = app.textFields["list.addField"]
        XCTAssertTrue(addField.waitForExistence(timeout: 30), "empty unlocked Inbox should appear")

        let title = "Notice add probe"
        Self.focusAndType(addField, title)
        submitAdd(in: app, field: addField)

        let row = todoRow(in: app, title: title)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "added to-do should appear")
        dismissKeyboardIfNeeded(in: app)

        try openWhenSheet(for: row, in: app)
        let sheet = app.descendants(matching: .any)["sheet.when"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "When sheet should present")
        let today = sheet.buttons["Today"].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5), "When Today should appear")
        activate(today)

        let notice = app.descendants(matching: .any)["notice.bar"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "Undo notice should appear")
        XCTAssertTrue(addField.waitForExistence(timeout: 5), "Add field should remain")
        XCTAssertTrue(addField.isHittable, "Add field should stay tappable while Undo is showing")

        let followUp = "Still can add"
        Self.focusAndType(addField, followUp)
        submitAdd(in: app, field: addField)
        XCTAssertTrue(
            todoRow(in: app, title: followUp).waitForExistence(timeout: 10),
            "Add should still create a to-do while the notice is visible"
        )
        #endif
    }

    /// Checklist edits persist; discarding the editor rolls back title and notes only.
    @MainActor
    func testChecklistDiscardKeepsChecklistEdits() throws {
        #if !DEBUG
        throw XCTSkip("DAYRULE_UI_TEST_UNLOCKED is Debug-only")
        #else
        let app = launchUnlockedVault()
        let addField = app.textFields["list.addField"]
        XCTAssertTrue(addField.waitForExistence(timeout: 30), "empty unlocked Inbox should appear")

        let title = "Checklist discard probe"
        Self.focusAndType(addField, title)
        submitAdd(in: app, field: addField)

        let row = todoRow(in: app, title: title)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "added to-do should appear")
        dismissKeyboardIfNeeded(in: app)
        activate(row)

        let editorTitle = editorTitleField(in: app)
        XCTAssertTrue(editorTitle.waitForExistence(timeout: 6), "editor should open")
        XCTAssertTrue(
            app.descendants(matching: .any)["editor.checklist.saveHint"].waitForExistence(timeout: 5),
            "checklist save hint should appear before editing"
        )

        let addChecklist = app.buttons["editor.checklist.add"]
        XCTAssertTrue(addChecklist.waitForExistence(timeout: 5), "Add checklist item")
        activate(addChecklist)
        let checklistField = app.textFields.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "editor.checklist.title.")
        ).firstMatch
        XCTAssertTrue(checklistField.waitForExistence(timeout: 5), "checklist field")
        Self.focusAndType(checklistField, "Keep me")

        Self.focusAndType(editorTitle, " changed")
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "editor Cancel")
        activate(cancel)

        XCTAssertTrue(
            app.alerts["Discard title and notes changes?"].waitForExistence(timeout: 5),
            "editor discard should name title and notes"
        )
        XCTAssertTrue(
            app.staticTexts["Checklist edits are already saved."].waitForExistence(timeout: 2),
            "discard should say checklist edits stay saved"
        )
        activate(app.buttons["sheet.discard.confirm"])

        XCTAssertTrue(row.waitForExistence(timeout: 5), "original to-do should remain")
        activate(row)
        XCTAssertTrue(editorTitleField(in: app).waitForExistence(timeout: 6), "editor should reopen")
        let reopenedTitle = editorTitleField(in: app)
        let titleValue = (reopenedTitle.value as? String) ?? reopenedTitle.label
        XCTAssertTrue(titleValue.contains(title), "discarded title change should roll back")
        XCTAssertFalse(titleValue.contains("changed"), "discarded title change should roll back")
        let kept = app.textFields.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "editor.checklist.title.")
        ).firstMatch
        XCTAssertTrue(kept.waitForExistence(timeout: 5), "checklist item should remain")
        let keptValue = (kept.value as? String) ?? kept.label
        XCTAssertTrue(keptValue.contains("Keep me"), "checklist edit should stay saved")
        #endif
    }

    #if os(iOS) && DEBUG
    /// Dragging off the list caused a UIKit abort in TestFlight build 46.
    @MainActor
    func testDraggingTodoOffListDoesNotCrash() {
        let (app, first, second) = launchInboxWithDragRows()
        let start = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // Stay over the detail column on iPad as the drag leaves the list.
        let offList = app.coordinate(withNormalizedOffset: CGVector(
            dx: (first.frame.midX - app.frame.minX) / app.frame.width, dy: 0.02
        ))
        // A 1.2s stationary hold opens the row menu. Press, then drag slowly so
        // the row lifts; a menu-only gesture must not pass this check.
        start.press(
            forDuration: 0.6,
            thenDragTo: offList,
            withVelocity: .slow,
            thenHoldForDuration: 0.4
        )

        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(
            app.buttons["When…"].exists || app.menuItems["When…"].exists,
            "off-list drag should lift the row instead of leaving the context menu up"
        )
        dismissRowMenuIfNeeded(in: app)
        assertRowOrder(first, above: second)
    }

    /// A lifted row dropped on another Inbox row must change the visible order.
    @MainActor
    func testDraggingTodoOntoAnotherRowReordersInbox() {
        let (app, first, second) = launchInboxWithDragRows()
        let centre = CGVector(dx: 0.5, dy: 0.5)
        first.coordinate(withNormalizedOffset: centre).press(
            forDuration: 0.6,
            thenDragTo: second.coordinate(withNormalizedOffset: centre),
            withVelocity: .slow,
            thenHoldForDuration: 0.4
        )
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(
            app.buttons["When…"].exists || app.menuItems["When…"].exists,
            "row drag should lift instead of leaving the context menu up"
        )
        assertRowOrder(second, above: first)
    }

    @MainActor
    private func launchInboxWithDragRows() -> (XCUIApplication, XCUIElement, XCUIElement) {
        let app = launchUnlockedVault()
        let addField = app.textFields["list.addField"]
        XCTAssertTrue(addField.waitForExistence(timeout: 30), "empty unlocked Inbox should appear")

        func add(_ title: String) -> XCUIElement {
            Self.focusAndType(addField, title)
            submitAdd(in: app, field: addField)
            let row = todoRow(in: app, title: title)
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            return row
        }
        let first = add("Drag crash probe A")
        let second = add("Drag crash probe B")
        if addField.exists { addField.typeText("\n") }
        assertRowOrder(first, above: second)
        return (app, first, second)
    }

    @MainActor
    private func assertRowOrder(
        _ upper: XCUIElement, above lower: XCUIElement,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        // Both rows can be hittable before the drop animation has moved them.
        let deadline = Date().addingTimeInterval(5)
        repeat {
            if upper.exists, lower.exists, upper.isHittable, lower.isHittable,
               upper.frame.midY < lower.frame.midY { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        } while Date() < deadline
        XCTFail("Expected both Inbox rows to be visible with \(upper) above \(lower)", file: file, line: line)
    }
    #endif

    #if os(macOS)
    /// Escape dismisses a DayruleSheet (`cancelAction` / `onExitCommand`).
    /// iOS uses Cancel / swipe; CI skips UITests, so this is a local Mac check.
    @MainActor
    func testWhenSheetDismissesWithEscape() throws {
        #if !DEBUG
        throw XCTSkip("DAYRULE_UI_TEST_UNLOCKED is Debug-only")
        #else
        let app = launchUnlockedVault()

        let addField = app.textFields["list.addField"]
        let inbox = app.descendants(matching: .any)["list.sidebar.inbox"]
        XCTAssertTrue(
            addField.waitForExistence(timeout: 45) || inbox.waitForExistence(timeout: 45),
            "empty unlocked Inbox should appear"
        )
        if inbox.exists { inbox.tap() }
        XCTAssertTrue(addField.waitForExistence(timeout: 10), "Add field on Inbox")

        let title = "Escape dismiss probe"
        Self.focusAndType(addField, title)
        submitAdd(in: app, field: addField)

        let row = todoRow(in: app, title: title)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "added to-do should appear")

        try openWhenSheet(for: row, in: app)

        let cancel = app.buttons["when.cancel"].firstMatch
        let cancelTitle = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(
            cancel.waitForExistence(timeout: 5) || cancelTitle.waitForExistence(timeout: 2),
            "When sheet should present"
        )

        app.typeKey(.escape, modifierFlags: [])

        XCTAssertTrue(
            row.waitForExistence(timeout: 5),
            "Escape should dismiss When and leave the to-do row"
        )
        XCTAssertFalse(
            cancel.waitForExistence(timeout: 2),
            "When Cancel must go away after Escape"
        )
        #endif
    }
    #endif

    /// Phone tabs: Fraunces page title stays pinned; no second system title on pull.
    @MainActor
    func testPhoneTabTitleChromeNoDuplicateSystemTitle() throws {
        #if !DEBUG
        throw XCTSkip("DAYRULE_UI_TEST_UNLOCKED is Debug-only")
        #else
        #if os(iOS)
        let app = launchUnlockedVault()

        let addField = app.textFields["list.addField"]
        XCTAssertTrue(addField.waitForExistence(timeout: 30), "empty unlocked Inbox should appear")

        let inboxHeaders = app.staticTexts.matching(NSPredicate(format: "label == %@", "Inbox"))
        XCTAssertGreaterThanOrEqual(inboxHeaders.count, 1)

        // Empty Inbox focuses Add, and the phone tab bar hides while the
        // keyboard is up. Dismiss it before tapping Browse.
        revealPhoneTabs(in: app)
        app.buttons["phone.tab.browse"].tap()
        XCTAssertTrue(
            app.staticTexts["Browse"].waitForExistence(timeout: 5),
            "Browse Fraunces title should appear"
        )

        app.buttons["phone.tab.inbox"].tap()
        XCTAssertTrue(addField.waitForExistence(timeout: 5))

        // Pull down: a scrolling system large title would add a second "Inbox".
        // Fraunces chrome may already sit in the nav-bar AX tree — compare counts.
        let inboxLabels = app.staticTexts.matching(NSPredicate(format: "label == %@", "Inbox"))
        let beforePull = inboxLabels.count
        let list = app.collectionViews.firstMatch
        if list.exists {
            list.swipeDown()
        } else {
            app.swipeDown()
        }
        XCTAssertEqual(
            inboxLabels.count,
            beforePull,
            "pull must not reveal a second system Inbox under Fraunces chrome"
        )
        #else
        throw XCTSkip("phone tabs are iOS-only")
        #endif
        #endif
    }

    /// Find uses the sidebar names for empty lists, and the project menu
    /// exposes Not now / Convert to To-Do (web find-menus e2e).
    @MainActor
    func testFindNamesAndProjectMenusMatch() throws {
        #if !DEBUG
        throw XCTSkip("DAYRULE_UI_TEST_UNLOCKED is Debug-only")
        #else
        continueAfterFailure = false
        let app = launchUnlockedVault()
        let addField = app.textFields["list.addField"]
        let inbox = app.descendants(matching: .any)["list.sidebar.inbox"]
        XCTAssertTrue(
            addField.waitForExistence(timeout: 30) || inbox.waitForExistence(timeout: 30),
            "empty unlocked Inbox should appear"
        )

        createEmptyList(in: app, choice: "browse.newProject", title: "New Project", titleField: "project.title")
        revealOrgChrome(in: app)
        assertFindShows(in: app, query: "New Project", result: "New Project")

        createEmptyList(in: app, choice: "browse.newArea", title: "New Area", titleField: "area.title")
        revealOrgChrome(in: app)
        assertFindShows(in: app, query: "New Area", result: "New Area")
        assertFindShows(in: app, query: "Untitled", result: "New Project")
        assertFindShows(in: app, query: "Untitled", result: "New Area")

        let projectRow = orgRow(in: app, title: "New Project")
        XCTAssertTrue(projectRow.waitForExistence(timeout: 8), "sidebar or Browse should list New Project")
        openOrgMenu(for: projectRow, in: app)
        XCTAssertTrue(
            menuItem(in: app, title: "Not now").waitForExistence(timeout: 5),
            "project menu should offer Not now"
        )
        XCTAssertTrue(menuItem(in: app, title: "Convert to To-Do").exists, "project menu should offer Convert to To-Do")
        XCTAssertTrue(menuItem(in: app, title: "Add Heading").exists, "project menu should offer Add Heading")
        dismissMenu(in: app)

        let areaRow = orgRow(in: app, title: "New Area")
        XCTAssertTrue(areaRow.waitForExistence(timeout: 8), "sidebar or Browse should list New Area")
        openOrgMenu(for: areaRow, in: app)
        XCTAssertTrue(
            menuItem(in: app, title: "New Project").waitForExistence(timeout: 5),
            "area menu should offer New Project"
        )
        dismissMenu(in: app)

        openProjectActions(in: app)
        XCTAssertTrue(
            menuItem(in: app, title: "Not now").waitForExistence(timeout: 5),
            "project ··· menu should offer Not now"
        )
        #endif
    }

    /// Locked Gate with a fresh memory Keychain so a leftover stay-unlocked
    /// wrap on the simulator/Mac cannot skip sign-in.
    @MainActor
    private func launchLockedGate() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DAYRULE_MEMORY_KEYCHAIN"] = "1"
        prepareLaunchArguments(app)
        launchPrepared(app)
        return app
    }

    @MainActor
    private func launchUnlockedVault() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DAYRULE_MEMORY_KEYCHAIN"] = "1"
        app.launchEnvironment["DAYRULE_UI_TEST_UNLOCKED"] = "1"
        prepareLaunchArguments(app)
        launchPrepared(app)
        return app
    }

    /// macOS restores "no windows" after a UI-test terminate. Ignore that
    /// saved state so WindowGroup presents the main window on every launch.
    @MainActor
    private func prepareLaunchArguments(_ app: XCUIApplication) {
        #if os(macOS)
        if !app.launchArguments.contains("-ApplePersistenceIgnoreState") {
            app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        }
        #endif
    }

    @MainActor
    private func launchPrepared(_ app: XCUIApplication) {
        #if os(macOS)
        // Stuck Debug Dayrule makes launch()'s terminate fail and leaves the
        // UI test attached to a process with no window. Leave a separately
        // installed Dayrule session alone.
        terminateTestOwnedDayrule()
        Thread.sleep(forTimeInterval: 1)
        #endif
        app.launch()
        #if os(macOS)
        app.activate()
        var window = app.windows.firstMatch
        if !window.waitForExistence(timeout: 8) {
            // A previous terminate can leave the next launch with menus and no
            // window. Relaunch once before failing the wait.
            terminateTestOwnedDayrule()
            Thread.sleep(forTimeInterval: 1)
            app.launch()
            app.activate()
            window = app.windows.firstMatch
        }
        XCTAssertTrue(window.waitForExistence(timeout: 15), "Mac Dayrule window should appear")
        if window.exists { window.click() }
        #endif
    }

    #if os(macOS)
    /// UI-test hosts live under DerivedData / Build/Products. An installed
    /// copy in /Applications is a different session.
    @MainActor
    private func terminateTestOwnedDayrule() {
        for running in NSRunningApplication.runningApplications(
            withBundleIdentifier: "uk.co.lessknown.dayrule"
        ) {
            guard isTestOwned(running) else { continue }
            _ = running.forceTerminate()
        }
    }

    private func isTestOwned(_ running: NSRunningApplication) -> Bool {
        let path = running.executableURL?.path ?? running.bundleURL?.path ?? ""
        return path.contains("/DerivedData/") || path.contains("/Build/Products/")
    }
    #endif

    /// Gate brand is a heading (`gate.brand`), not a StaticText labelled Dayrule.
    @MainActor
    private func assertGateBrand(_ app: XCUIApplication) {
        let brand = app.descendants(matching: .any)["gate.brand"]
        XCTAssertTrue(brand.waitForExistence(timeout: 20), "Gate brand should appear")
        XCTAssertEqual(brand.label, "Dayrule")
    }

    /// iPad portrait can hide the split sidebar. Landscape or the toggle
    /// restores the list rows so their accessible names can be checked.
    @MainActor
    private func revealSidebarIfNeeded(in app: XCUIApplication) {
        let today = app.descendants(matching: .any)["list.sidebar.today"]
        if today.waitForExistence(timeout: 2) { return }
        #if os(iOS)
        XCUIDevice.shared.orientation = .landscapeLeft
        #endif
        if today.waitForExistence(timeout: 3) { return }
        let toggle = app.buttons["ToggleSidebar"].exists
            ? app.buttons["ToggleSidebar"]
            : app.buttons["Toggle Sidebar"]
        if toggle.waitForExistence(timeout: 3) {
            activate(toggle)
        }
    }

    @MainActor
    private func revealPhoneTabs(in app: XCUIApplication) {
        let browse = app.buttons["phone.tab.browse"]
        if browse.waitForExistence(timeout: 1) { return }
        // Empty Return/Done resigns Add focus and brings the tabs back.
        // Simulator hardware keyboard can leave the software keyboard off-screen,
        // so swipe and tap miss it.
        let addField = app.textFields["list.addField"]
        if addField.exists {
            addField.typeText("\n")
        }
        if !browse.waitForExistence(timeout: 2) {
            let done = app.keyboards.buttons["Done"]
            if done.exists { done.tap() }
        }
        XCTAssertTrue(
            browse.waitForExistence(timeout: 5),
            "phone tabs should appear after dismissing the Add keyboard"
        )
    }

    @MainActor
    private func todoRow(in app: XCUIApplication, title: String) -> XCUIElement {
        // Match the row itself. After Return, Add can still hold the typed title
        // and would otherwise win `firstMatch`.
        app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@ AND (label CONTAINS %@ OR value CONTAINS %@)",
                "list.todo.",
                title,
                title
            )
        ).firstMatch
    }

    /// A cancelled drag can leave the row context menu up; dismiss it so later
    /// existence checks are not blocked by the overlay.
    @MainActor
    private func dismissRowMenuIfNeeded(in app: XCUIApplication) {
        let whenAction = app.buttons["When…"].firstMatch
        let whenMenu = app.menuItems["When…"].firstMatch
        guard whenAction.waitForExistence(timeout: 1) || whenMenu.exists else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
    }

    /// iOS long-press and Mac right-click both open the row menu that owns When….
    @MainActor
    private func openWhenSheet(for row: XCUIElement, in app: XCUIApplication) throws {
        #if os(macOS)
        row.rightClick()
        #else
        row.press(forDuration: 1.0)
        #endif
        let whenAction = app.buttons["When…"].firstMatch
        let whenMenu = app.menuItems["When…"].firstMatch
        if whenAction.waitForExistence(timeout: 3) {
            whenAction.tap()
        } else if whenMenu.waitForExistence(timeout: 3) {
            #if os(macOS)
            // Context-menu items often expose a zero-size `menuAction:` proxy,
            // so typeahead + Return is more reliable than a synthesized click.
            app.typeKey("w", modifierFlags: [])
            app.typeKey(.return, modifierFlags: [])
            #else
            whenMenu.tap()
            #endif
        } else {
            XCTFail("When… should appear on the to-do row menu")
            return
        }
        XCTAssertTrue(
            app.descendants(matching: .any)["sheet.when"].waitForExistence(timeout: 5)
                || app.buttons["when.cancel"].waitForExistence(timeout: 2)
                || app.buttons["Cancel"].waitForExistence(timeout: 2),
            "When sheet should present"
        )
    }

    /// iOS long-press and Mac right-click both open the row menu that owns Deadline….
    @MainActor
    private func openDeadlineSheet(for row: XCUIElement, in app: XCUIApplication) throws {
        #if os(macOS)
        row.rightClick()
        #else
        row.press(forDuration: 1.0)
        #endif
        let deadlineAction = app.buttons["Deadline…"].firstMatch
        let deadlineMenu = app.menuItems["Deadline…"].firstMatch
        if deadlineAction.waitForExistence(timeout: 3) {
            deadlineAction.tap()
        } else if deadlineMenu.waitForExistence(timeout: 3) {
            #if os(macOS)
            app.typeKey("d", modifierFlags: [])
            app.typeKey(.return, modifierFlags: [])
            #else
            deadlineMenu.tap()
            #endif
        } else {
            XCTFail("Deadline… should appear on the to-do row menu")
            return
        }
        XCTAssertTrue(
            app.textFields["deadline.field"].waitForExistence(timeout: 5)
                || app.buttons["deadline.useCalendar"].waitForExistence(timeout: 2),
            "Deadline sheet should present"
        )
    }

    @MainActor
    private func editorTitleField(in app: XCUIApplication) -> XCUIElement {
        let field = app.textFields["editor.title"]
        if field.exists { return field }
        let view = app.textViews["editor.title"]
        if view.exists { return view }
        return app.descendants(matching: .any)["editor.title"]
    }

    @MainActor
    private func createEmptyList(
        in app: XCUIApplication,
        choice: String,
        title: String,
        titleField: String
    ) {
        revealOrgChrome(in: app)
        app.activate()
        let newList = newListButton(in: app)
        XCTAssertTrue(newList.waitForExistence(timeout: 8), "New List should appear")
        activate(newList)
        let option = app.buttons[choice]
        XCTAssertTrue(option.waitForExistence(timeout: 5), "\(title) should appear")
        activate(option)
        let titleFieldEl = app.descendants(matching: .any)[titleField]
        let addFieldId = titleField == "project.title" ? "project.addField" : "area.addField"
        XCTAssertTrue(
            titleFieldEl.waitForExistence(timeout: 8)
                || app.textFields[addFieldId].waitForExistence(timeout: 3)
                || orgRow(in: app, title: title).waitForExistence(timeout: 3),
            "\(title) should appear after creating the list"
        )
        dismissKeyboardIfNeeded(in: app)
    }

    @MainActor
    private func newListButton(in app: XCUIApplication) -> XCUIElement {
        let button = app.buttons["browse.newList"]
        if button.exists { return button }
        return app.descendants(matching: .any)["browse.newList"]
    }

    @MainActor
    private func activate(_ element: XCUIElement) {
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }

    @MainActor
    private func revealOrgChrome(in app: XCUIApplication) {
        #if os(iOS)
        // Empty Inbox focuses Add, and the keyboard hides the phone tab bar.
        // Dismiss first so Browse / Inbox exist before choosing a path.
        dismissKeyboardIfNeeded(in: app)
        let browse = app.buttons["phone.tab.browse"]
        if browse.waitForExistence(timeout: 2) || app.buttons["phone.tab.inbox"].exists {
            revealPhoneTabs(in: app)
            app.buttons["phone.tab.browse"].tap()
        } else if !app.buttons["browse.newList"].exists {
            let toggle = app.buttons["ToggleSidebar"].exists
                ? app.buttons["ToggleSidebar"]
                : app.buttons["Toggle Sidebar"]
            if toggle.waitForExistence(timeout: 2) {
                toggle.tap()
            }
        }
        #endif
        dismissKeyboardIfNeeded(in: app)
    }

    @MainActor
    private func dismissKeyboardIfNeeded(in app: XCUIApplication) {
        #if os(iOS)
        guard app.keyboards.firstMatch.exists else { return }
        let hideOnKeyboard = app.keyboards.buttons["Hide keyboard"]
        let hide = app.buttons["Hide keyboard"]
        let keyboardDone = app.keyboards.buttons["Done"]
        let done = app.buttons["Done"]
        if hideOnKeyboard.exists, hideOnKeyboard.isHittable {
            hideOnKeyboard.tap()
        } else if hide.exists, hide.isHittable {
            hide.tap()
        } else if keyboardDone.exists, keyboardDone.isHittable {
            keyboardDone.tap()
        } else if done.exists, done.isHittable {
            done.tap()
        } else if !resignFocusedField(in: app) {
            if app.navigationBars.firstMatch.exists {
                app.navigationBars.firstMatch.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)
                ).tap()
            } else {
                app.swipeDown()
            }
        }
        if app.keyboards.firstMatch.exists {
            app.swipeDown()
        }
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 3)
        #endif
    }

    /// Empty Return resigns Add and the project / area title fields.
    @MainActor
    private func resignFocusedField(in app: XCUIApplication) -> Bool {
        #if os(iOS)
        for id in ["project.title", "area.title", "project.addField", "area.addField", "list.addField"] {
            let field = app.textFields[id]
            if field.exists {
                field.typeText("\n")
                return true
            }
        }
        let search = app.searchFields.firstMatch
        if search.exists {
            search.typeText("\n")
            return true
        }
        #endif
        return false
    }

    @MainActor
    private func assertFindShows(in app: XCUIApplication, query: String, result: String) {
        openFind(in: app)
        let field = findField(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Find field should appear")
        activate(field)
        field.typeText(query)
        let hit = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@ AND (label CONTAINS %@ OR value CONTAINS %@)",
                "find.row.",
                result,
                result
            )
        ).firstMatch
        XCTAssertTrue(
            hit.waitForExistence(timeout: 5),
            "Find should show \(result) for \(query)"
        )
        let close = app.buttons["find.close"]
        if close.waitForExistence(timeout: 2) {
            activate(close)
        } else {
            activate(app.buttons["Cancel"].firstMatch)
        }
        XCTAssertTrue(
            field.waitForNonExistence(timeout: 5)
                || app.buttons["sidebar.find"].waitForExistence(timeout: 5),
            "Find should dismiss"
        )
    }

    @MainActor
    private func openFind(in app: XCUIApplication) {
        let sidebarFind = app.buttons["sidebar.find"]
        if sidebarFind.waitForExistence(timeout: 3) {
            activate(sidebarFind)
            return
        }
        #if os(macOS)
        app.typeKey("f", modifierFlags: .command)
        #else
        XCTFail("Find control should appear")
        #endif
    }

    @MainActor
    private func findField(in app: XCUIApplication) -> XCUIElement {
        let named = app.textFields["find.field"]
        if named.exists { return named }
        let search = app.searchFields.firstMatch
        if search.exists { return search }
        return app.textFields["Find"]
    }

    @MainActor
    private func orgRow(in app: XCUIApplication, title: String) -> XCUIElement {
        let sidebar = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@ AND (label CONTAINS %@ OR value CONTAINS %@)",
                "list.sidebar.",
                title,
                title
            )
        ).firstMatch
        if sidebar.exists { return sidebar }
        return app.staticTexts[title].firstMatch
    }

    @MainActor
    private func openOrgMenu(for row: XCUIElement, in app: XCUIApplication) {
        #if os(macOS)
        row.rightClick()
        #else
        row.press(forDuration: 1.0)
        #endif
    }

    @MainActor
    private func menuItem(in app: XCUIApplication, title: String) -> XCUIElement {
        let button = app.buttons[title].firstMatch
        if button.exists { return button }
        return app.menuItems[title].firstMatch
    }

    @MainActor
    private func dismissMenu(in app: XCUIApplication) {
        #if os(macOS)
        app.typeKey(.escape, modifierFlags: [])
        #else
        app.tap()
        #endif
    }

    @MainActor
    private func openProjectActions(in app: XCUIApplication) {
        let projectRow = orgRow(in: app, title: "New Project")
        if projectRow.waitForExistence(timeout: 5) {
            activate(projectRow)
        }
        let actions = app.buttons["project.actions"].firstMatch
        XCTAssertTrue(actions.waitForExistence(timeout: 8), "Project actions should appear")
        activate(actions)
    }

    /// Mac Add keeps keyboard focus; Return submits even when the plus disc tap misses.
    @MainActor
    private func submitAdd(in app: XCUIApplication, field: XCUIElement) {
        let addBtn = app.buttons["list.addButton"]
        XCTAssertTrue(addBtn.waitForExistence(timeout: 5))
        #if os(macOS)
        field.typeText("\n")
        #else
        if addBtn.isEnabled {
            addBtn.tap()
        } else {
            field.typeText("\n")
        }
        #endif
    }

    /// Brief settle after `tap` so `typeText` does not race focus on Mac.
    @MainActor
    private static func focusAndType(_ field: XCUIElement, _ text: String) {
        field.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        field.typeText(text)
    }

    #if os(macOS)
    /// Issues macOS raises on elements that AppKit and SwiftUI own, not the app.
    /// Apple's own SwiftUI apps (Calculator, Passwords) fail the audit on the same
    /// elements. Everything inside the window's content is still audited.
    @MainActor
    private static func isPlatformOwned(
        _ issue: XCUIAccessibilityAuditIssue,
        window: CGRect,
        touchBarFrames: Set<String>
    ) -> Bool {
        guard let element = issue.element else {
            // Raised without an element whenever any SwiftUI text field has focus,
            // even one with no modifiers.
            return issue.auditType == .parentChild
        }
        switch element.elementType {
        case .touchBar:
            // SwiftUI's window controller always supplies a Touch Bar, even on
            // Macs without one.
            return true
        case .menuButton where issue.auditType == .action:
            // SwiftUI Menu on this macOS exposes no AXPress; AppKit pop-ups do.
            return true
        case .splitGroup:
            // NavigationSplitView's AppKit split; role description is the name.
            return element.label.isEmpty
                || element.label.localizedCaseInsensitiveCompare("split group") == .orderedSame
        case .group:
            // SwiftUI hosting view fills the window. Split columns match the
            // window height and sit on a leading or trailing edge. App-owned
            // groups keep an identifier or a real label.
            guard element.identifier.isEmpty else { return false }
            let unnamed = element.label.isEmpty
                || element.label.localizedCaseInsensitiveCompare("group") == .orderedSame
            guard unnamed else { return false }
            let fullHeight = abs(element.frame.height - window.height) < 2
            let fullWidth = abs(element.frame.width - window.width) < 2
            let hugsLeading = abs(element.frame.minX - window.minX) < 2
            let hugsTrailing = abs(element.frame.maxX - window.maxX) < 2
            let hugsTop = abs(element.frame.minY - window.minY) < 2
            let hugsBottom = abs(element.frame.maxY - window.maxY) < 2
            return (fullWidth && fullHeight)
                || (fullHeight && (hugsLeading || hugsTrailing))
                || (fullWidth && (hugsTop || hugsBottom))
        default:
            // Touch Bar items a focused field adds (text suggestions).
            return touchBarFrames.contains(NSStringFromRect(element.frame))
        }
    }
    #endif
}
