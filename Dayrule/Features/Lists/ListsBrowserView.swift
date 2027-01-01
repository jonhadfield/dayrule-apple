import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

private struct WhenTarget: Identifiable {
    var id: String { ids.joined(separator: ",") }
    var ids: [ID]
}

/// Phone stack routes (PLAN §6.5: home → list → project / area).
private enum PhoneRoute: Hashable {
    case list(ListName)
    case project(ID)
    case area(ID)
}

/// Split-view detail stack: a project or area opened from the sidebar.
private enum OrgRoute: Hashable {
    case project(ID)
    case area(ID)
}

/// Compact bottom bar: daily path + Browse (Backlog / Done / Trash / projects / areas).
private enum PhoneTab: Hashable, CaseIterable {
    case inbox, today, scheduled, browse

    var title: String {
        switch self {
        case .inbox: "Inbox"
        case .today: "Today"
        case .scheduled: "Scheduled"
        case .browse: "Browse"
        }
    }

    /// Same glyphs as `ListName` / web Lucide; Browse is native-only.
    var systemImage: String {
        switch self {
        case .inbox: ListName.inbox.systemImage
        case .today: ListName.today.systemImage
        case .scheduled: ListName.scheduled.systemImage
        case .browse: "folder"
        }
    }

    var listName: ListName? {
        switch self {
        case .inbox: .inbox
        case .today: .today
        case .scheduled: .scheduled
        case .browse: nil
        }
    }

    static func tab(for list: ListName) -> PhoneTab? {
        switch list {
        case .inbox: .inbox
        case .today: .today
        case .scheduled: .scheduled
        default: nil
        }
    }

    /// Lists shown under Browse (primary three live on the tab bar).
    static let browseLists: [ListName] = [.backlog, .done, .trash]
}

/// List shell (M3): Inbox → Trash over Entities from the vault / store.
struct ListsBrowserView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selection: ListName? = .inbox
    /// Compact: Browse root; push for Backlog / Done / Trash / projects / areas.
    @State private var phonePath: [PhoneRoute] = []
    @State private var phoneTab: PhoneTab = .inbox
    @State private var didApplyDefaultList = false
    /// Add drafts live in an `@Observable` store observed only by the pinned
    /// Add bar — typing must not invalidate this shell (and re-walk lists).
    @State private var addDrafts = ListAddDrafts()
    /// Survives Mac sleep/wake `splitLayoutEpoch` remount (project/area Add drafts).
    @State private var orgDrafts = OrgDetailDrafts()
    /// Bumped to ask the Add bar to focus (Home Screen / ⌘N).
    @State private var addFocusNonce = 0
    /// Capture When chip to arm when `addFocusNonce` bumps (Mac ⇧⌘N / ⇧⌘Y).
    @State private var addFocusWhen: AddWhenChoice?
    @State private var whenTarget: WhenTarget?
    @State private var deadlineTarget: WhenTarget?
    @State private var tagTarget: WhenTarget?
    @State private var moveTarget: WhenTarget?
    @State private var repeatTarget: EditTarget?
    @State private var reminderTarget: EditTarget?
    @State private var editTarget: EditTarget?
    @State private var orgPath: [OrgRoute] = []
    /// Find result held until the sheet has gone, so navigation isn't fought by the dismissal.
    @State private var pendingFind: Find.Result?
    @State private var confirmEmptyTrash = false
    @State private var keyboardVisible = false
    @State private var detailWidth: CGFloat = 0
    /// Multi-select mode (PLAN §6.5): bar replaces Add; taps toggle membership.
    @State private var selecting = false
    @State private var selectedIds: Set<ID> = []
    @State private var showNewList = false
    /// VoiceOver focus restore after Settings / Find / list sheets dismiss.
    @AccessibilityFocusState private var a11yFocus: DayruleA11yFocus?
    @State private var restoreA11yTo: DayruleA11yFocus?
    /// Split column visibility — owned so we can replace the system sidebar
    /// toggle (white Liquid Glass pill) with a plain paper toolbar button.
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    #if os(macOS)
    /// Bumped after system/display wake so `NavigationSplitView` remounts.
    /// AppKit can leave List/sidebar content scrolled under the titlebar after
    /// sleep (clipped rows, toolbar glyphs over the list, sidebar under traffic lights).
    @State private var splitLayoutEpoch = 0
    @State private var splitLayoutRecoveryTask: Task<Void, Never>?
    #endif
    /// Sidebar badges / org tree — refreshed on entity/linger changes only, so a
    /// sidebar click doesn’t re-walk every to-do just to flip the selection bar.
    @State private var cachedSidebarCounts = Lists.SidebarCounts(inbox: 0, today: 0, overdue: 0)
    @State private var cachedBrowseTree = Lists.BrowseTree(looseProjects: [], areaGroups: [])
    @State private var cachedTrashCount = 0
    @State private var cachedBacklogCount = 0
    @State private var cachedDoneCount = 0
    /// Visible-list row snapshots. A class so a body read can fill a miss
    /// without writing `@State` values and invalidating the view again.
    @State private var listCache = ListRenderCache()
    @ScaledMetric(relativeTo: .body) private var browseIconWidth: CGFloat = 22
    @ScaledMetric(relativeTo: .caption2) private var phoneTabMinHeight: CGFloat = Tokens.minHit
    @ScaledMetric(relativeTo: .body) private var phoneTabIconSlot: CGFloat = Tokens.phoneTabIconSlot
    @Environment(\.dayruleTextSizeBump) private var textBump
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bottomChromeTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    private struct EditTarget: Identifiable {
        var id: ID
    }

    private var activeList: ListName { selection ?? .inbox }
    private var isCompact: Bool { horizontalSizeClass == .compact }
    /// iPhone lock is the leading toolbar glyph; iPad lock sits on the trailing side.
    private var phoneLockLeadingNudge: CGFloat {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone ? Tokens.iosCompactLockLeadingNudge : 0
        #else
        0
        #endif
    }

    var body: some View {
        // Split the modifier chain so the type checker can finish (CI Release).
        browserWithMacChrome
            .environment(\.dayruleDenseLayout, !isCompact)
            .modifier(DayruleDenseBodyFont(dense: !isCompact))
    }

    /// Phone vs split shell only (PLAN §6.2 / decision 48 dense on regular width).
    @ViewBuilder
    private var browserRoot: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        if isCompact {
            phoneBrowser(colors: colors)
        } else {
            // Duo book pose: keep the split entirely on one side of an
            // active fold (same FoldSafeContainer as Gate). Flat open is
            // a no-op (no division → full container).
            FoldSafeContainer {
                splitBrowser(colors: colors)
            }
        }
    }

    private var browserWithSidebarLifecycle: some View {
        browserRoot
            .onAppear {
                refreshSidebarCache()
                applyDefaultDestinationIfNeeded()
            }
            .onChange(of: model.entitiesEpoch) { _, _ in
                refreshSidebarCache()
            }
            .onChange(of: model.linger.ids) { _, _ in
                refreshSidebarCache()
            }
            .onChange(of: model.vaultLoading) { _, loading in
                if !loading { applyDefaultDestinationIfNeeded() }
            }
            .onChange(of: selection) { _, _ in
                if !isCompact { orgPath = [] }
                exitSelecting()
            }
            .onChange(of: phoneTab) { _, _ in
                exitSelecting()
            }
            .onChange(of: phonePath) { _, path in
                if let name = path.reversed().compactMap({ route -> ListName? in
                    if case .list(let n) = route { return n }
                    return nil
                }).first {
                    selection = name
                }
            }
            .onChange(of: addFocusNonce) { _, _ in
                #if os(macOS)
                MacSidebarFocus.yieldToAdd()
                #endif
            }
    }

    private var browserWithSheets: some View {
        browserWithSidebarLifecycle
            .sheet(isPresented: $model.showSettings, onDismiss: {
                model.endSettingsPresentation()
                flushA11yRestore()
            }) {
                SettingsView(model: model)
                    .onAppear { model.beginSettingsPresentation() }
            }
            .sheet(item: $whenTarget, onDismiss: flushA11yRestore) { target in
                WhenSheetView(model: model, ids: target.ids)
            }
            .sheet(item: $deadlineTarget, onDismiss: flushA11yRestore) { target in
                DeadlineSheetView(model: model, ids: target.ids)
            }
            .sheet(item: $tagTarget, onDismiss: flushA11yRestore) { target in
                TagSheetView(model: model, ids: target.ids)
            }
            .sheet(item: $moveTarget, onDismiss: flushA11yRestore) { target in
                MoveSheetView(model: model, ids: target.ids)
            }
            .sheet(item: $repeatTarget, onDismiss: flushA11yRestore) { target in
                RepeatSheetView(model: model, todoId: target.id)
            }
            .sheet(item: $reminderTarget, onDismiss: flushA11yRestore) { target in
                ReminderSheetView(model: model, todoId: target.id)
            }
            // PLAN §6.5: the editor is full screen on a phone, a sheet elsewhere.
            .sheet(item: editorSheetTarget, onDismiss: flushA11yRestore) { target in
                ItemEditorSheet(model: model, id: target.id)
            }
            #if os(iOS)
            .fullScreenCover(item: editorCoverTarget, onDismiss: flushA11yRestore) { target in
                ItemEditorSheet(model: model, id: target.id)
            }
            #endif
            .sheet(isPresented: $model.showFind, onDismiss: {
                applyPendingFind()
                // Selecting a to-do opens the editor next — keep restore on that
                // row for the editor’s dismiss instead of jumping back to Find.
                if let id = editTarget?.id {
                    restoreA11yTo = .todo(id)
                } else {
                    flushA11yRestore()
                }
            }) {
                QuickFindView(model: model) { result in
                    pendingFind = result
                }
            }
            .onChange(of: model.showSettings) { _, on in
                if on { noteA11yRestoreIfNeeded(.settings) }
            }
            .onChange(of: model.showFind) { _, on in
                if on { noteA11yRestoreIfNeeded(.find) }
            }
            .onChange(of: showNewList) { was, on in
                if was, !on { flushA11yRestore() }
                if on { noteA11yRestoreIfNeeded(.newList) }
            }
    }

    private var browserWithMacChrome: some View {
        browserWithSheets
            .onChange(of: model.pendingMacChromeAction) { _, action in
                guard let action else { return }
                model.pendingMacChromeAction = nil
                handleMacChromeAction(action)
            }
            .onChange(of: model.pendingFocusAdd) { _, pending in
                if pending != nil { consumeFocusAddIfReady() }
            }
            .onChange(of: model.phase) { _, phase in
                if phase == .unlocked { consumeFocusAddIfReady() }
            }
            .onChange(of: model.vaultLoading) { _, loading in
                if !loading { consumeFocusAddIfReady() }
            }
            .onChange(of: model.dismissChromeEpoch) { _, _ in
                dismissLocalSheets()
            }
            .onChange(of: localSheetPresented) { _, presented in
                model.macLocalSheetPresented = presented
            }
            .onChange(of: selectedIds) { _, ids in
                model.hasMacListSelection = selecting && !ids.isEmpty
            }
            .onChange(of: selecting) { _, on in
                model.hasMacListSelection = on && !selectedIds.isEmpty
            }
            .onAppear {
                model.macLocalSheetPresented = localSheetPresented
                model.hasMacListSelection = selecting && !selectedIds.isEmpty
            }
            .onDisappear {
                model.macLocalSheetPresented = false
                model.hasMacListSelection = false
            }
    }

    /// Local list sheets (not Settings / Find / Help — those live on `AppModel`).
    private var localSheetPresented: Bool {
        whenTarget != nil
            || deadlineTarget != nil
            || tagTarget != nil
            || moveTarget != nil
            || repeatTarget != nil
            || reminderTarget != nil
            || editTarget != nil
            || showNewList
    }

    private func dismissLocalSheets() {
        whenTarget = nil
        deadlineTarget = nil
        tagTarget = nil
        moveTarget = nil
        repeatTarget = nil
        reminderTarget = nil
        editTarget = nil
        showNewList = false
        model.macLocalSheetPresented = false
    }

    private func noteA11yRestore(_ target: DayruleA11yFocus) {
        restoreA11yTo = target
    }

    /// Menu / system shortcuts may open Settings or Find without going through
    /// the toolbar button — keep a sensible restore target if none was noted.
    private func noteA11yRestoreIfNeeded(_ target: DayruleA11yFocus) {
        if restoreA11yTo == nil {
            restoreA11yTo = target
        }
    }

    private func noteA11yRestore(todoIds ids: [ID]) {
        if let id = ids.first {
            restoreA11yTo = .todo(id)
        }
    }

    private func flushA11yRestore() {
        let target = restoreA11yTo
        restoreA11yTo = nil
        AccessibilityFocusRestore.afterDismiss {
            a11yFocus = target
        }
    }

    private func presentWhen(ids: [ID]) {
        noteA11yRestore(todoIds: ids)
        whenTarget = WhenTarget(ids: ids)
    }

    private func presentDeadline(ids: [ID]) {
        noteA11yRestore(todoIds: ids)
        deadlineTarget = WhenTarget(ids: ids)
    }

    private func presentTags(ids: [ID]) {
        noteA11yRestore(todoIds: ids)
        tagTarget = WhenTarget(ids: ids)
    }

    private func presentMove(ids: [ID]) {
        noteA11yRestore(todoIds: ids)
        moveTarget = WhenTarget(ids: ids)
    }

    private func presentRepeat(todoId: ID) {
        noteA11yRestore(.todo(todoId))
        repeatTarget = EditTarget(id: todoId)
    }

    private func presentReminder(todoId: ID) {
        noteA11yRestore(.todo(todoId))
        reminderTarget = EditTarget(id: todoId)
    }

    private func presentEditor(id: ID) {
        noteA11yRestore(.todo(id))
        editTarget = EditTarget(id: id)
    }

    private func handleMacChromeAction(_ action: AppModel.MacChromeAction) {
        switch action {
        case .trashSelection:
            trashSelection()
        case .whenToday:
            applyWhenToSelection(.today)
        case .whenTomorrow:
            applyWhenToSelection(.tomorrowDate)
        case .whenBacklog:
            applyWhenToSelection(.backlog)
        case .whenNotNow:
            applyWhenToSelection(.notNow)
        case .newProject:
            addProject(areaId: areaIdForNewProject)
        case .newArea:
            addArea()
        }
    }

    /// Home Screen / menu New To-Do: focus Add on the chosen list after unlock (PLAN §1 / §6.6).
    private func consumeFocusAddIfReady() {
        guard let pending = model.pendingFocusAdd, model.phase == .unlocked, !model.vaultLoading else { return }
        model.pendingFocusAdd = nil
        model.showSettings = false
        model.showFind = false
        model.showHelp = false
        exitSelecting()
        phonePath = []
        orgPath = []
        switch pending.target {
        case .inbox:
            phoneTab = .inbox
            selection = .inbox
        case .today:
            phoneTab = .today
            selection = .today
        case .scheduled:
            phoneTab = .scheduled
            selection = .scheduled
        case .backlog:
            selection = .backlog
            navigatePhone(to: .backlog)
        }
        // Wait a turn so the Add row is on screen before focusing.
        let seedWhen = pending.when
        Task { @MainActor in
            addFocusWhen = seedWhen
            addFocusNonce &+= 1
        }
    }

    private enum SelectionWhen {
        case today
        case tomorrowDate
        case backlog
        case notNow
    }

    private func applyWhenToSelection(_ when: SelectionWhen) {
        let ids = Array(selectedIds)
        guard !ids.isEmpty else { return }
        let before = model.entities
        do {
            try model.store.run("When") { d, env in
                let cmd: Commands.When = {
                    switch when {
                    case .today: return .today
                    case .tomorrowDate: return .date(When.addLocalDays(env.today, 1))
                    case .backlog: return .ready
                    case .notNow: return .later
                    }
                }()
                try Commands.setWhen(d, env, ids: ids, when: cmd)
            }
            guard model.entities != before else {
                exitSelecting()
                return
            }
            model.noteEntitiesChanged()
            model.feedbackSelection(source: "when")
            let label: String = {
                switch when {
                case .today:
                    return ids.count == 1 ? "Moved 1 to-do to Today" : "Moved \(ids.count) to-dos to Today"
                case .tomorrowDate:
                    return ids.count == 1 ? "Moved 1 to-do to Tomorrow" : "Moved \(ids.count) to-dos to Tomorrow"
                case .backlog:
                    return ids.count == 1 ? "Moved 1 to-do to Backlog" : "Moved \(ids.count) to-dos to Backlog"
                case .notNow:
                    return ids.count == 1 ? "Moved 1 to-do to Not now" : "Moved \(ids.count) to-dos to Not now"
                }
            }()
            model.undoNotice(label)
            exitSelecting()
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    /// Prefer the open area; otherwise the area of the open project (PLAN §6.6 New List).
    private var areaIdForNewProject: ID? {
        if case .area(let id) = orgPath.last { return id }
        if case .area(let id) = phonePath.last { return id }
        if case .project(let id) = orgPath.last {
            return model.entities.projects[id]?.areaId
        }
        if case .project(let id) = phonePath.last {
            return model.entities.projects[id]?.areaId
        }
        return nil
    }

    private var editorSheetTarget: Binding<EditTarget?> {
        Binding(
            get: { isCompact ? nil : editTarget },
            set: { editTarget = $0 }
        )
    }

    private var editorCoverTarget: Binding<EditTarget?> {
        Binding(
            get: { isCompact ? editTarget : nil },
            set: { editTarget = $0 }
        )
    }

    // MARK: - Phone (NavigationStack) / regular (NavigationSplitView)

    @ViewBuilder
    private func phoneBrowser(colors: DayruleColors) -> some View {
        VStack(spacing: 0) {
            NavigationStack(path: $phonePath) {
                // No transition on the stack root: it hides the large title on iOS 26.
                // Tabs switch instantly, as system tab bars do.
                phoneTabRoot(colors: colors)
                    .id(phoneTab)
                    .toolbar {
                        chromeToolbar(colors: colors)
                    }
                    .navigationDestination(for: PhoneRoute.self) { route in
                        switch route {
                        case .list(let name):
                            listDetail(list: name, colors: colors)
                        case .project(let projectId):
                            ProjectDetailView(
                                model: model,
                                projectId: projectId,
                                onOpenProject: { id in phonePath.append(.project(id)) },
                                orgDrafts: orgDrafts
                            )
                            .toolbar { chromeToolbar(colors: colors) }
                        case .area(let areaId):
                            AreaDetailView(
                                model: model,
                                areaId: areaId,
                                onOpenProject: { projectId in phonePath.append(.project(projectId)) },
                                orgDrafts: orgDrafts
                            )
                            .toolbar { chromeToolbar(colors: colors) }
                        }
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !keyboardVisible {
                phoneTabBar(colors: colors)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
            }
        }
        .background(colors.bg)
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(Motion.system(Motion.standard)) { keyboardVisible = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(Motion.system(Motion.standard)) { keyboardVisible = false }
        }
        #endif
    }

    @ViewBuilder
    private func phoneTabRoot(colors: DayruleColors) -> some View {
        switch phoneTab {
        case .browse:
            sidebarList(colors: colors, phoneLinks: true)
                .navigationTitle("Browse")
                .dayruleListNavChrome(colors: colors)
                // Same Fraunces inset as Inbox / Today / Scheduled so tab
                // switches do not swap system large title ↔ custom chrome.
                .dayrulePageTitle("Browse")
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    ListNoticeHost(model: model)
                }
        case .inbox:
            listDetail(list: .inbox, colors: colors)
        case .today:
            listDetail(list: .today, colors: colors)
        case .scheduled:
            listDetail(list: .scheduled, colors: colors)
        }
    }

    private func phoneTabBar(colors: DayruleColors) -> some View {
        HStack(spacing: 0) {
            ForEach(PhoneTab.allCases, id: \.self) { tab in
                let selected = phoneTab == tab
                Button {
                    let changed = tab != phoneTab
                    selectTab(tab)
                    if changed {
                        model.feedbackTabChange()
                    }
                } label: {
                    VStack(spacing: Tokens.Space.xs) {
                        if !dynamicTypeSize.isAccessibilitySize {
                            Image(systemName: tab.systemImage)
                                .symbolVariant(selected ? .fill : .none)
                                .frame(height: phoneTabIconSlot, alignment: .center)
                                .accessibilityHidden(true)
                        }
                        Text(tab.title)
                            .font(DayruleType.tabLabel)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // Top-align in the hit target; height scales with caption2.
                    .frame(maxWidth: .infinity, minHeight: phoneTabMinHeight, alignment: .top)
                    .padding(.top, Tokens.Space.s)
                    .padding(.bottom, dynamicTypeSize.isAccessibilitySize ? Tokens.Space.s : 0)
                    .foregroundStyle(selected ? colors.accent : colors.textSecondary)
                    .dayruleAnimation(Motion.quick, value: selected)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.tab.\(String(describing: tab))")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, Tokens.Space.xs)
        // Text-style tab labels; scaled min height; AX sizes drop the icon so
        // the title can grow (decision 66 Dynamic Type polish).
        // Paint into the home-indicator inset so the empty band under the
        // labels is tab chrome, not orphaned page paper.
        .background(colors.sidebar.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            colors.hairline.frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    /// Single entry point for tab changes, so the tab and its path always move together.
    /// Re-tapping the active tab pops back to its root.
    private func selectTab(_ tab: PhoneTab, path: [PhoneRoute] = []) {
        if tab != phoneTab {
            phoneTab = tab
        }
        phonePath = path
        if let name = tab.listName {
            selection = name
        }
    }

    /// After unlock: Today if it has work, otherwise Inbox.
    private func applyDefaultDestinationIfNeeded() {
        guard !didApplyDefaultList else { return }
        guard !model.vaultLoading else { return }
        let preferToday = !Lists.today(model.entities, ctx).isEmpty
        let name: ListName = preferToday ? .today : .inbox
        selection = name
        if isCompact {
            selectTab(preferToday ? .today : .inbox)
        }
        didApplyDefaultList = true
        // Empty Inbox after unlock: put the caret in Add so the next move is write.
        if name == .inbox, Lists.inbox(model.entities, ctx).isEmpty {
            Task { @MainActor in
                addFocusWhen = nil
                addFocusNonce &+= 1
            }
        }
    }

    /// Ideal Mac sidebar width — kept in sync with `MacSidebarChrome` / columnWidth.
    private static let macSidebarWidth: CGFloat = 270

    @ViewBuilder
    private func splitBrowser(colors: DayruleColors) -> some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebarList(colors: colors, phoneLinks: false)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Sidebar")
                .navigationTitle("Dayrule")
                .navigationSplitViewColumnWidth(
                    min: 260,
                    ideal: Self.macSidebarWidth,
                    max: 360
                )
                // Drop the system sidebar toggle — its Liquid Glass pill reads as
                // a white disc on paper. Paper chip overlays this column’s
                // trailing edge so it tracks divider drags.
                .toolbar(removing: .sidebarToggle)
                #if os(macOS)
                .overlay(alignment: .topTrailing) {
                    if columnVisibility != .detailOnly {
                        sidebarCollapseButton()
                            .padding(.trailing, Tokens.rowInset)
                            // Titlebar centre ≈ detail toolbar row (Lock / Find).
                            .padding(.top, 10)
                            .help("Toggle Sidebar")
                            .ignoresSafeArea(edges: .top)
                    }
                }
                #endif
        } detail: {
            NavigationStack(path: $orgPath) {
                listDetail(list: activeList, colors: colors)
                    .toolbar {
                        // When the sidebar is collapsed, keep a toggle on detail
                        // so the rail can be opened again.
                        chromeToolbar(
                            colors: colors,
                            includeSidebarToggle: columnVisibility == .detailOnly
                        )
                    }
                    .navigationDestination(for: OrgRoute.self) { route in
                        switch route {
                        case .project(let projectId):
                            ProjectDetailView(
                                model: model,
                                projectId: projectId,
                                onOpenProject: { id in orgPath.append(.project(id)) },
                                orgDrafts: orgDrafts
                            )
                            .environment(
                                \.dayruleLeadingListRail,
                                !isCompact && columnVisibility != .detailOnly
                            )
                            .toolbar {
                                chromeToolbar(
                                    colors: colors,
                                    includeSidebarToggle: columnVisibility == .detailOnly
                                )
                            }
                        case .area(let areaId):
                            AreaDetailView(
                                model: model,
                                areaId: areaId,
                                onOpenProject: { projectId in orgPath.append(.project(projectId)) },
                                orgDrafts: orgDrafts
                            )
                            .environment(
                                \.dayruleLeadingListRail,
                                !isCompact && columnVisibility != .detailOnly
                            )
                            .toolbar {
                                chromeToolbar(
                                    colors: colors,
                                    includeSidebarToggle: columnVisibility == .detailOnly
                                )
                            }
                        }
                    }
            }
            .modifier(SyncNeedsUpdateBannerInsetHost(model: model, colors: colors))
            // After the inset so the strip inherits the iPad reading column.
            .environment(\.dayruleReadingMargin, readingMargin)
            .environment(
                \.dayruleLeadingListRail,
                !isCompact && columnVisibility != .detailOnly
            )
        }
        #if os(macOS)
        // Remount after wake — keeps selection/path state on this view.
        .id(splitLayoutEpoch)
        .onReceive(
            NSWorkspace.shared.notificationCenter
                .publisher(for: NSWorkspace.didWakeNotification)
        ) { _ in
            scheduleMacSplitLayoutRecovery()
        }
        .onReceive(
            NSWorkspace.shared.notificationCenter
                .publisher(for: NSWorkspace.screensDidWakeNotification)
        ) { _ in
            scheduleMacSplitLayoutRecovery()
        }
        #endif
    }

    #if os(macOS)
    /// Remount the split after AppKit finishes its own wake layout pass.
    private func scheduleMacSplitLayoutRecovery() {
        splitLayoutRecoveryTask?.cancel()
        splitLayoutRecoveryTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            splitLayoutEpoch &+= 1
        }
    }
    #endif

    /// Collapse control drawn in the sidebar column (titlebar trailing).
    @ViewBuilder
    private func sidebarCollapseButton() -> some View {
        Button {
            columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
        } label: {
            DayruleToolbarGlyph(systemImage: "sidebar.left")
        }
        .buttonStyle(.plain)
        .help("Toggle Sidebar")
        .accessibilityLabel("Toggle Sidebar")
        .accessibilityInputLabels(["Toggle Sidebar", "Sidebar", "Hide Sidebar", "Show Sidebar"])
    }

    /// Lock · Find · Settings (Refresh lives under Settings → Sync now).
    /// `includeSidebarToggle` is for collapsed-sidebar detail only.
    @ToolbarContentBuilder
    private func chromeToolbar(
        colors: DayruleColors,
        includeSidebarToggle: Bool = false
    ) -> some ToolbarContent {
        // Paper chips (sidebar fill + hairline) — hide Liquid Glass so it does
        // not replace them with white pills.
        if includeSidebarToggle {
            ToolbarItem(placement: .navigation) {
                sidebarCollapseButton()
            }
            .dayruleHideToolbarGlass()
        }
        ToolbarItem(placement: .navigation) {
            Button {
                model.lockNow()
            } label: {
                DayruleToolbarGlyph(systemImage: "lock")
            }
            .buttonStyle(.plain)
            #if os(iOS)
            // Phone lock is leading. Toolbar padding only moved half the
            // requested inset, so offset the circle onto the list mark centre.
            .offset(x: phoneLockLeadingNudge)
            #endif
            .help("Lock (⇧⌘L)")
            .accessibilityLabel("Lock")
            .accessibilityInputLabels(["Lock", "Lock Dayrule", "Lock app"])
        }
        .dayruleHideToolbarGlass()
        ToolbarItem(placement: .primaryAction) {
            Button {
                noteA11yRestore(.find)
                model.showFind = true
            } label: {
                DayruleToolbarGlyph(systemImage: "magnifyingglass")
            }
            .buttonStyle(.plain)
            .help("Find (⌘F)")
            .accessibilityLabel("Find")
            .accessibilityInputLabels(["Find", "Search", "Quick Find"])
            .accessibilityIdentifier("sidebar.find")
            .accessibilityFocused($a11yFocus, equals: .find)
        }
        .dayruleHideToolbarGlass()
        ToolbarItem(placement: .primaryAction) {
            Button {
                noteA11yRestore(.settings)
                model.showSettings = true
            } label: {
                DayruleToolbarGlyph(systemImage: "gearshape")
            }
            .buttonStyle(.plain)
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")
            .accessibilityInputLabels(["Settings", "Preferences"])
            .accessibilityFocused($a11yFocus, equals: .settings)
        }
        .dayruleHideToolbarGlass()
    }

    @ViewBuilder
    private func sidebarList(colors: DayruleColors, phoneLinks: Bool) -> some View {
        if phoneLinks {
            List {
                phoneBrowseRows(colors: colors)
            }
            .listStyle(.plain)
            .dayrulePaperList(macScrollFill: colors.bg)
            // Phone Browse links use the 44-point hit target.
            .environment(\.defaultMinListRowHeight, Tokens.minHit)
            .scrollContentBackground(.hidden)
            .background(colors.bg)
            .modifier(SyncNeedsUpdateAnimationModifier(model: model))
        } else {
            sidebarColumnBody(colors: colors)
        }
    }

    /// Mac / iPad sidebar list + New List footer.
    @ViewBuilder
    private func sidebarColumnBody(colors: DayruleColors) -> some View {
        // Selection is drawn by the row itself. The List binding stays on the
        // remembered list while an area or project is open, because a nil
        // selection drops the iPad detail stack. Writes are ignored until a
        // list row is chosen, so opening a project cannot restore the previous
        // list. Keyboard arrows still move the List selection while a list is open.
        List(selection: sidebarListSelection) {
            sidebarRows(colors: colors)
        }
        .accessibilityLabel("Sidebar")
        .modifier(SidebarKeyboardMoveModifier(
            enabled: !orgPath.isEmpty,
            move: moveSidebarSelection
        ))
        .listStyle(.sidebar)
        // No macScrollFill — keep the system sidebar’s muted taupe overlay knobs.
        .dayrulePaperList()
        .listRowSeparator(.hidden)
        .scrollContentBackground(.hidden)
        .background(colors.sidebar.ignoresSafeArea())
        #if os(macOS)
        .background(
            MacSidebarChrome(
                idealWidth: Self.macSidebarWidth,
                minWidth: 260,
                maxWidth: 360,
                fill: colors.sidebar
            )
        )
        #endif
        .modifier(SyncNeedsUpdateAnimationModifier(model: model))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // One footer row: New List shares the sidebar icon/title columns;
            // sync dot sits trailing where count badges live.
            // Same height as pinned Add so the two shelves share one baseline.
            HStack(alignment: .center, spacing: 0) {
                Color.clear
                    .frame(width: 3, height: 1)
                    .padding(.trailing, 8)
                newListMenu(colors: colors)
                Spacer(minLength: 0)
                SyncStatusChrome(model: model, compact: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Trailing matches the sidebar badge column (plain List trailing
            // inset ≈ rowInset). Footer leading puts the plus on the Inbox /
            // Today icon rail.
            .padding(.leading, Tokens.sidebarFooterLeading)
            .padding(.trailing, Tokens.rowInset)
            .frame(height: Tokens.macBottomChromeHeight)
            .background(colors.sidebar)
            .overlay(alignment: .top) {
                colors.hairline.frame(height: 1)
            }
        }
    }

    private func listImage(_ name: ListName) -> String {
        name.systemImage
    }

    /// Phone Browse: ALL-CAPS park lists with circular counts + PROJECTS / areas (PLAN §6.5).
    @ViewBuilder
    private func phoneBrowseRows(colors: DayruleColors) -> some View {
        if model.needsServerSignIn {
            syncSignInBanner(colors: colors)
                .dayruleListChromePadding(Tokens.pageMarkLeading)
                .listRowInsets(EdgeInsets())
                .listRowBackground(colors.bg)
                .listRowSeparator(.hidden)
        } else {
            SyncStatusChrome(model: model)
                .listRowBackground(colors.bg)
                .listRowSeparator(.hidden)
            SyncNeedsUpdateBanner(model: model, colors: colors, hideSeparator: true)
        }
        ForEach(PhoneTab.browseLists, id: \.self) { name in
            NavigationLink(value: PhoneRoute.list(name)) {
                HStack(spacing: 12) {
                    Image(systemName: listImage(name))
                        .font(.body)
                        .foregroundStyle(name.tint(colors))
                        .frame(width: browseIconWidth)
                        .accessibilityHidden(true)
                    Text(name.title)
                        .font(.body.weight(.medium))
                        .textCase(.uppercase)
                        .tracking(0.5)
                        .foregroundStyle(colors.text)
                    Spacer(minLength: 0)
                    if let count = browseCount(for: name) {
                        DayruleCountBadge(count: count, style: .ring)
                    }
                }
                .frame(minHeight: Tokens.minHit)
            }
            .accessibilityIdentifier("list.sidebar.\(name.rawValue)")
            .listRowBackground(colors.bg)
            .dayruleDrawnRowRule(colors: colors)
            .modifier(sidebarDropModifier(SidebarDrop.action(for: name, today: ctx.today)))
        }
        newListTrigger(colors: colors, style: .browseRow)
            .listRowBackground(colors.bg)
            .dayruleDrawnRowRule(colors: colors)

        let tree = cachedBrowseTree
        if !tree.looseProjects.isEmpty {
            Section {
                ForEach(tree.looseProjects, id: \.id) { project in
                    phoneProjectLink(project, colors: colors)
                }
            } header: {
                DayruleSectionHeader(title: "Projects", tone: .muted, style: .caps)
            }
        }
        ForEach(tree.areaGroups) { group in
            Section {
                NavigationLink(value: PhoneRoute.area(group.area.id)) {
                    phoneOrgLabel(
                        title: areaTitle(group.area),
                        systemImage: "shippingbox",
                        colors: colors
                    )
                }
                .accessibilityIdentifier("list.sidebar.area.\(group.area.id)")
                .contextMenu { areaContextMenu(group.area) }
                .listRowBackground(colors.bg)
                .dayruleDrawnRowRule(colors: colors)
                .modifier(sidebarDropModifier(SidebarDrop.action(areaId: group.area.id)))
                ForEach(group.projects, id: \.id) { project in
                    phoneProjectLink(project, colors: colors)
                }
            }
        }
    }

    private func phoneProjectLink(_ project: Project, colors: DayruleColors) -> some View {
        NavigationLink(value: PhoneRoute.project(project.id)) {
            phoneOrgLabel(
                title: projectTitle(project),
                systemImage: "bookmark",
                colors: colors
            )
        }
        .accessibilityIdentifier("list.sidebar.project.\(project.id)")
        .contextMenu { projectContextMenu(project) }
        .listRowBackground(colors.bg)
        .dayruleDrawnRowRule(colors: colors)
        .modifier(sidebarDropModifier(SidebarDrop.action(projectId: project.id)))
    }

    private func phoneOrgLabel(title: String, systemImage: String, colors: DayruleColors) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body)
                .foregroundStyle(colors.textSecondary)
                .frame(width: browseIconWidth)
                .accessibilityHidden(true)
            Text(title)
                .dayruleRowTitle()
                .foregroundStyle(colors.text)
            Spacer(minLength: 0)
        }
        .frame(minHeight: Tokens.minHit)
    }

    /// Stays on the remembered list while an area or project is open. A nil
    /// List selection drops the iPad detail stack, so the project page never
    /// appears. The visible highlight still follows the open area or project.
    /// Writes are ignored until a list is chosen.
    private var sidebarListSelection: Binding<ListName?> {
        Binding(
            get: {
                if case .list(let name) = displayedSidebarSelection { return name }
                return selection ?? .inbox
            },
            set: { newValue in
                guard orgPath.isEmpty, let newValue else { return }
                selection = newValue
            }
        )
    }

    private var sidebarKeyboardDestinations: [SidebarDisplayedSelection] {
        let tree = cachedBrowseTree
        return SidebarDisplayedSelection.destinations(
            lists: ListName.allCases.filter { $0 != .notNow },
            looseProjectIDs: tree.looseProjects.map(\.id),
            areaGroups: tree.areaGroups.map { group in
                (areaID: group.area.id, projectIDs: group.projects.map(\.id))
            }
        )
    }

    private func moveSidebarSelection(by delta: Int) {
        guard let next = displayedSidebarSelection.moved(
            by: delta,
            in: sidebarKeyboardDestinations,
            fallbackList: selection ?? .inbox
        ) else { return }
        switch next {
        case .list(let name):
            chooseSidebarList(name)
        case .area(let id):
            chooseSidebarArea(id)
        case .project(let id):
            chooseSidebarProject(id)
        case .unmarked:
            break
        }
    }

    private func chooseSidebarList(_ name: ListName) {
        selection = name
        orgPath = []
        claimSidebarKeyboardFocus()
    }

    private func chooseSidebarArea(_ id: ID) {
        orgPath = [.area(id)]
        claimSidebarKeyboardFocus()
    }

    private func chooseSidebarProject(_ id: ID) {
        orgPath = [.project(id)]
        claimSidebarKeyboardFocus()
    }

    private func claimSidebarKeyboardFocus() {
        #if os(macOS)
        MacSidebarFocus.claim()
        #endif
    }

    private var displayedSidebarSelection: SidebarDisplayedSelection {
        let tree = cachedBrowseTree
        let areaIDs = Set(tree.areaGroups.map(\.area.id))
        let projectIDs = Set(
            tree.looseProjects.map(\.id) + tree.areaGroups.flatMap { $0.projects.map(\.id) }
        )
        let path: [SidebarOrgDestination] = orgPath.map { route in
            switch route {
            case .area(let id): .area(id)
            case .project(let id): .project(id)
            }
        }
        return SidebarDisplayedSelection.resolve(
            selectedList: selection,
            orgPath: path,
            visibleAreaIDs: areaIDs,
            visibleProjectIDs: projectIDs
        )
    }

    @ViewBuilder
    private func sidebarRows(colors: DayruleColors) -> some View {
        let names = ListName.allCases.filter { $0 != .notNow }
        let displayed = displayedSidebarSelection
        ForEach(names, id: \.self) { name in
            let selected = displayed == .list(name)
            HStack(spacing: 0) {
                // 3pt terracotta bar marks the selection on iPad and Mac (PLAN §6.5 / §6.6).
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(selected ? colors.accent : .clear)
                    .frame(width: 3)
                    .padding(.trailing, 8)
                    .accessibilityHidden(true)
                Label {
                    Text(name.title)
                        .dayruleRowTitle()
                        .foregroundStyle(colors.text)
                } icon: {
                    Image(systemName: listImage(name))
                        .foregroundStyle(name.tint(colors))
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(name.title)
                .accessibilityAddTraits(.isButton)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("list.sidebar.\(name.rawValue)")
                Spacer()
                if let badge = badge(for: name) {
                    DayruleCountBadge(
                        count: badge,
                        overdue: name == .today ? counts.overdue : 0,
                        style: .plain
                    )
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                chooseSidebarList(name)
            }
            .tag(Optional(name))
            .listRowBackground(selected ? colors.selectedRow : Color.clear)
            .modifier(sidebarDropModifier(SidebarDrop.action(for: name, today: ctx.today)))
        }
        let tree = cachedBrowseTree
        if !tree.looseProjects.isEmpty {
            Section {
                ForEach(tree.looseProjects, id: \.id) { project in
                    sidebarProjectRow(project, colors: colors)
                }
            } header: {
                DayruleSectionHeader(title: "Projects", tone: .muted, style: .caps, surface: .sidebar)
            }
        }
        ForEach(tree.areaGroups) { group in
            Section {
                sidebarOrgRow(
                    title: areaTitle(group.area),
                    systemImage: "shippingbox",
                    selected: displayed == .area(group.area.id),
                    identifier: "list.sidebar.area.\(group.area.id)",
                    colors: colors
                ) {
                    chooseSidebarArea(group.area.id)
                }
                .contextMenu { areaContextMenu(group.area) }
                .modifier(sidebarDropModifier(SidebarDrop.action(areaId: group.area.id)))
                ForEach(group.projects, id: \.id) { project in
                    sidebarProjectRow(project, colors: colors)
                }
            }
        }
    }

    private func sidebarProjectRow(_ project: Project, colors: DayruleColors) -> some View {
        sidebarOrgRow(
            title: projectTitle(project),
            systemImage: "bookmark",
            selected: displayedSidebarSelection == .project(project.id),
            identifier: "list.sidebar.project.\(project.id)",
            colors: colors
        ) {
            chooseSidebarProject(project.id)
        }
        .contextMenu { projectContextMenu(project) }
        .modifier(sidebarDropModifier(SidebarDrop.action(projectId: project.id)))
    }

    private func sidebarDropModifier(_ action: SidebarDropAction) -> SidebarDropDestination {
        SidebarDropDestination(action: action) { ids in
            applySidebarDrop(ids: ids, action: action)
        }
    }

    private func applySidebarDrop(ids: [ID], action: SidebarDropAction) {
        let todoIds = ids.filter { model.entities.todos[$0] != nil }
        guard !todoIds.isEmpty else { return }
        let before = model.entities
        let openBefore = model.openWorkCount(in: activeList)
        let completing = todoIds.filter { model.isOpenItem($0) }
        do {
            try model.store.run("Drop") { d, env in
                try SidebarDrop.perform(action, draft: d, env: env, ids: todoIds)
            }
            guard model.entities != before else { return }
            model.noteEntitiesChanged()
            switch action {
            case .complete:
                if !completing.isEmpty {
                    model.feedbackCompleted(list: activeList, openBefore: openBefore, source: "dropComplete")
                }
            case .trash:
                model.feedbackTrash()
            case .move, .when:
                model.feedbackSelection(source: "drop")
            }
            exitSelecting()
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    @ViewBuilder
    private func projectContextMenu(_ project: Project) -> some View {
        Button {
            addSidebarHeading(project)
        } label: {
            Label("Add Heading", systemImage: "text.badge.plus")
        }
        .accessibilityIdentifier("sidebar.project.addHeading")
        Button {
            toggleSidebarProjectComplete(project)
        } label: {
            if project.status == .open {
                Label("Complete Project", systemImage: "checkmark.circle")
            } else {
                Label("Reopen Project", systemImage: "arrow.uturn.backward.circle")
            }
        }
        Button {
            parkSidebarProject(project)
        } label: {
            Label("Not now", systemImage: "hourglass")
        }
        .accessibilityIdentifier("sidebar.project.notNow")
        .accessibilityInputLabels(["Not now", "Move to Not now"])
        Button {
            convertSidebarProject(project)
        } label: {
            Label("Convert to To-Do", systemImage: "checklist")
        }
        .accessibilityIdentifier("sidebar.project.convert")
        Menu {
            Button {
                moveSidebarProject(project, areaId: nil)
            } label: {
                Label("No area", systemImage: "bookmark")
            }
            let areas = model.entities.areas.values
                .filter { $0.trashedAt == nil }
                .sorted { Order.compareKeys($0.order, $1.order) < 0 }
            ForEach(areas, id: \.id) { area in
                Button {
                    moveSidebarProject(project, areaId: area.id)
                } label: {
                    Text(area.title.isEmpty ? "New Area" : area.title)
                }
            }
        } label: {
            Label("Move…", systemImage: "arrow.right.square")
        }
        Button(role: .destructive) {
            trashSidebarProject(project)
        } label: {
            Label("Move to Trash", systemImage: "trash")
        }
    }

    private func moveSidebarProject(_ project: Project, areaId: ID?) {
        let title = projectTitle(project)
        let before = model.entities
        do {
            try model.store.run("Move Project") { d, env in
                try Commands.moveProject(d, env, id: project.id, areaId: areaId)
            }
            guard model.entities != before else { return }
            model.noteEntitiesChanged()
            model.feedbackSelection(source: "move")
            if let areaId, let areaTitle = model.entities.areas[areaId]?.title, !areaTitle.isEmpty {
                model.undoNotice("Moved \(title) to \(areaTitle)")
            } else if areaId != nil {
                model.undoNotice("Moved \(title) to area")
            } else {
                model.undoNotice("Moved \(title) out of area")
            }
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    @ViewBuilder
    private func areaContextMenu(_ area: Area) -> some View {
        Button {
            addProject(areaId: area.id)
        } label: {
            Label("New Project", systemImage: "bookmark")
        }
        .accessibilityIdentifier("sidebar.area.newProject")
        Button(role: .destructive) {
            trashSidebarArea(area)
        } label: {
            Label("Move to Trash", systemImage: "trash")
        }
        .accessibilityIdentifier("sidebar.area.trash")
    }

    private func addSidebarHeading(_ project: Project) {
        do {
            _ = try model.store.run("New Heading") { d, env in
                try Commands.createHeading(d, env, projectId: project.id, title: "New Heading")
            }
            model.noteEntitiesChanged()
            openProject(project.id)
        } catch {
            model.notices.post(Notice(kind: .error, message: error.localizedDescription))
        }
    }

    private func toggleSidebarProjectComplete(_ project: Project) {
        let title = projectTitle(project)
        let status: Status = project.status == .open ? .completed : .open
        let openBefore = model.openWorkCount(in: activeList)
        let before = model.entities
        model.store.run(status == .completed ? "Complete Project" : "Reopen Project") { d, env in
            Commands.setStatus(d, env, ids: [project.id], status: status)
        }
        guard model.entities != before else { return }
        model.noteEntitiesChanged()
        if status == .completed {
            model.feedbackCompleted(list: activeList, openBefore: openBefore, source: "completeProject")
            model.undoNotice("Completed \(title)")
        } else {
            model.feedbackReopen()
        }
    }

    private func parkSidebarProject(_ project: Project) {
        let title = projectTitle(project)
        do {
            try model.store.run("Not now") { d, env in
                try Commands.setWhen(d, env, ids: [project.id], when: .later)
            }
            model.noteEntitiesChanged()
            model.undoNotice("Moved \(title) to Not now")
        } catch {
            model.notices.post(Notice(kind: .error, message: error.localizedDescription))
        }
    }

    private func convertSidebarProject(_ project: Project) {
        let title = projectTitle(project)
        do {
            _ = try model.store.run("Convert to To-Do") { d, env in
                try Commands.convertProjectToTodo(d, env, projectId: project.id)
            }
            model.noteEntitiesChanged()
            model.undoNotice("Converted \(title) to a to-do")
            clearOrgNavigation(matching: .project(project.id))
        } catch {
            model.notices.post(Notice(kind: .error, message: error.localizedDescription))
        }
    }

    private func trashSidebarProject(_ project: Project) {
        let title = projectTitle(project)
        let before = model.entities
        model.store.run("Trash Project") { d, env in
            Commands.trashItems(d, env, ids: [project.id])
        }
        guard model.entities != before else { return }
        model.noteEntitiesChanged()
        model.feedbackTrash()
        model.undoNotice("Moved \(title) to Trash")
        clearOrgNavigation(matching: .project(project.id))
    }

    private func trashSidebarArea(_ area: Area) {
        let title = areaTitle(area)
        let before = model.entities
        model.store.run("Trash Area") { d, env in
            Commands.trashItems(d, env, ids: [area.id])
        }
        guard model.entities != before else { return }
        model.noteEntitiesChanged()
        model.feedbackTrash()
        model.undoNotice("Moved \(title) to Trash")
        clearOrgNavigation(matching: .area(area.id))
    }

    private func clearOrgNavigation(matching route: OrgRoute) {
        if orgPath.contains(route) {
            orgPath = []
        }
        phonePath.removeAll { phone in
            switch (phone, route) {
            case (.project(let a), .project(let b)), (.area(let a), .area(let b)):
                return a == b
            default:
                return false
            }
        }
    }

    private func sidebarOrgRow(
        title: String,
        systemImage: String,
        selected: Bool,
        identifier: String,
        colors: DayruleColors,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(selected ? colors.accent : .clear)
                    .frame(width: 3)
                    .padding(.trailing, 8)
                Label {
                    Text(title)
                        .dayruleRowTitle()
                        .foregroundStyle(colors.text)
                } icon: {
                    Image(systemName: systemImage)
                        .foregroundStyle(colors.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .listRowBackground(selected ? colors.selectedRow : Color.clear)
    }

    private func projectTitle(_ project: Project) -> String {
        project.title.isEmpty ? "New Project" : project.title
    }

    private func areaTitle(_ area: Area) -> String {
        area.title.isEmpty ? "New Area" : area.title
    }

    /// Paper New List control (web Sidebar). System `Menu` uses footnote-sized
    /// pull-downs on Mac and a compact List picker on iPhone — both too small
    /// next to 15pt / body rows.
    private enum NewListTriggerStyle {
        case browseRow
        case sidebarFooter
    }

    private func newListTrigger(colors: DayruleColors, style: NewListTriggerStyle) -> some View {
        Button {
            noteA11yRestore(.newList)
            showNewList = true
        } label: {
            switch style {
            case .browseRow:
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .dayruleRowTitle()
                        .foregroundStyle(colors.textSecondary)
                        .frame(width: browseIconWidth)
                        .accessibilityHidden(true)
                    Text("New List")
                        .dayruleRowTitle(.medium)
                        .foregroundStyle(colors.textSecondary)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: Tokens.minHit)
            case .sidebarFooter:
                NewListFooterLabel(colors: colors)
            }
        }
        .buttonStyle(.plain)
        .controlSize(.regular)
        .accessibilityLabel("New List")
        .accessibilityInputLabels(["New List", "Add List", "Create List"])
        .accessibilityIdentifier("browse.newList")
        .accessibilityFocused($a11yFocus, equals: .newList)
        .popover(isPresented: $showNewList, arrowEdge: style == .sidebarFooter ? .top : .bottom) {
            newListPicker(colors: colors)
                .presentationCompactAdaptation(.popover)
        }
    }

    private func newListMenu(colors: DayruleColors) -> some View {
        newListTrigger(colors: colors, style: .sidebarFooter)
    }

    private func newListPicker(colors: DayruleColors) -> some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.radiusPopover, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            newListChoice(
                title: "New Project",
                systemImage: "bookmark",
                identifier: "browse.newProject",
                colors: colors,
                action: { addProject() }
            )
            newListChoice(
                title: "New Area",
                systemImage: "shippingbox",
                identifier: "browse.newArea",
                colors: colors,
                action: { addArea() }
            )
        }
        .padding(Tokens.Space.xs)
        .frame(minWidth: 176)
        .background(colors.bg)
        .clipShape(shape)
        .overlay(shape.strokeBorder(colors.hairline, lineWidth: 1))
        .presentationBackground(colors.bg)
    }

    private func newListChoice(
        title: String,
        systemImage: String,
        identifier: String,
        colors: DayruleColors,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            showNewList = false
            action()
        } label: {
            HStack(spacing: Tokens.Space.s) {
                Image(systemName: systemImage)
                    .dayruleRowTitle()
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(title)
                    .dayruleRowTitle()
                    .foregroundStyle(colors.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Tokens.Space.s)
            .frame(
                maxWidth: .infinity,
                minHeight: Tokens.rowMinHeight(dense: !isCompact),
                alignment: .leading
            )
        }
        .buttonStyle(.dayruleRow)
        .clipShape(RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous))
        .accessibilityIdentifier(identifier)
    }

    private struct NewListFooterLabel: View {
        let colors: DayruleColors
        @State private var hovering = false

        var body: some View {
            Label {
                Text("New List")
                    .dayruleRowTitle()
            } icon: {
                Image(systemName: "plus")
                    .dayruleRowTitle()
                    // Match the sidebar Label icon column so “New List” shares
                    // the Inbox / Today title rail (plus is narrower than tray).
                    .frame(width: Tokens.sidebarFooterIconColumn, alignment: .center)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(colors.textSecondary)
            .padding(.vertical, Tokens.Space.xs)
            // Hover fill expands without shifting the glyph/title columns.
            .background {
                RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous)
                    .fill(hovering ? colors.hairline.opacity(0.6) : Color.clear)
                    .padding(.horizontal, -Tokens.Space.s)
            }
            .contentShape(RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous))
            .onHover { hovering = $0 }
        }
    }

    private func browseCount(for name: ListName) -> Int? {
        switch name {
        case .backlog: cachedBacklogCount
        case .done: cachedDoneCount
        case .trash: cachedTrashCount
        default: nil
        }
    }

    /// Centres the list in a reading column on wide iPad windows. Mac lists
    /// and iPad split layouts with a visible sidebar stay on the leading rail.
    private var readingMargin: CGFloat {
        Tokens.readingMargin(
            width: detailWidth,
            compact: isCompact,
            leadingRail: !isCompact && columnVisibility != .detailOnly
        )
    }

    /// Inbox / Today / Backlog / Scheduled — same lists that used to host inline Add.
    private func listAllowsPinnedAdd(_ list: ListName) -> Bool {
        list == .inbox || list == .today || list == .backlog || list == .scheduled
    }

    /// Sticky paper Add under the scrolling rows; keeps checkbox alignment (decision 19).
    @ViewBuilder
    private func pinnedPaperAdd(list: ListName, colors: DayruleColors) -> some View {
        // Separate view observes `addDrafts` so keystrokes don’t rebuild `List`.
        PinnedListAddBar(
            drafts: addDrafts,
            list: list,
            colors: colors,
            focusNonce: addFocusNonce,
            seedWhen: addFocusWhen,
            keepFocusAfterSubmit: list != .scheduled,
            onWhenChipChange: { model.feedbackSelection(source: "addChip") }
        ) { title, when in
            addTodo(to: list, title: title, when: when)
        }
    }

    @ViewBuilder
    private func listDetail(list: ListName, colors: DayruleColors) -> some View {
        // Observe overlay epoch so Today / Scheduled rebuild when calendars refresh.
        let _ = model.calendarOverlay.epoch
        List {
            if list == .backlog {
                backlogSections(colors: colors)
            } else if list == .scheduled {
                scheduledSections(colors: colors)
            } else {
                let listRows = rows(for: list)
                let todayCal =
                    list == .today ? model.calendarOverlay.events(on: ctx.today) : []
                if listRows.isEmpty, todayCal.isEmpty {
                    // Never replace existing rows with a sync banner — that races Add in e2e
                    // and hides todos for the whole push/pull.
                    emptyRow(list: list)
                } else {
                    ForEach(todayCal) { event in
                        CalendarEventRow(event: event)
                    }
                    let peers = listRows.filter(\.isTodo).map(\.id)
                    let onMoveOK = listRows.allSatisfy(\.isTodo)
                        && ListReorder.allowsDrag(in: list)
                        && !selecting
                    #if os(iOS)
                    #if compiler(>=6.4)
                    if #available(iOS 27.0, *) {
                        ForEach(listRows, id: \.id) { row in
                            reorderableListRow(row, list: list, colors: colors, peers: peers)
                        }
                        .reorderable()
                    } else {
                        // iOS 18–26: List dropDestination does not fire, and
                        // pairing onMove with row draggable aborts in UIKit.
                        ForEach(listRows, id: \.id) { row in
                            reorderableListRow(row, list: list, colors: colors, peers: peers)
                        }
                        .onMove { source, destination in
                            moveTodos(peers: peers, source: source, destination: destination, list: list)
                        }
                        .moveDisabled(!onMoveOK)
                    }
                    #else
                    // Xcode 16.4 cannot type-check `reorderable()`.
                    ForEach(listRows, id: \.id) { row in
                        reorderableListRow(row, list: list, colors: colors, peers: peers)
                    }
                    .onMove { source, destination in
                        moveTodos(peers: peers, source: source, destination: destination, list: list)
                    }
                    .moveDisabled(!onMoveOK)
                    #endif
                    #else
                    ForEach(listRows, id: \.id) { row in
                        reorderableListRow(row, list: list, colors: colors, peers: peers)
                    }
                    .onMove { source, destination in
                        moveTodos(peers: peers, source: source, destination: destination, list: list)
                    }
                    .moveDisabled(!onMoveOK)
                    #endif
                }
            }
        }
        .listStyle(.plain)
        .accessibilityLabel(list.title)
        #if os(iOS)
        .modifier(IOSListReorderAvailability(
            enabled: !selecting && ListReorder.allowsDrag(in: list),
            grouped: list == .backlog
        ) { sources, collection, before, atEnd in
            if list == .backlog {
                applyGroupedListReorder(
                    sources: sources,
                    collection: collection,
                    before: before,
                    atEnd: atEnd
                )
            } else {
                applyListReorder(
                    sources: sources,
                    before: before,
                    atEnd: atEnd,
                    peers: rows(for: list).filter(\.isTodo).map(\.id),
                    list: list
                )
            }
        })
        #endif
        // Sidebar-tinted knobs (not page `bg`) so the detail rail matches the
        // left column’s light-brown overlay instead of cool system grey.
        .dayrulePaperList(macScrollFill: colors.sidebar)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(list.title)
        .dayruleListNavChrome(colors: colors)
        .scrollContentBackground(.hidden)
        .background(colors.bg)
        #if !os(macOS)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            detailWidth = width
        }
        #endif
        // Mac plain Lists ignore scroll `contentMargins`, and `.padding` on the
        // List alone shifts chrome without moving rows. iOS insets scroll
        // content here; chrome reads `dayruleReadingMargin`. Mac lists stay
        // unpadded so title and checkbox columns remain locked.
        #if !os(macOS)
        .contentMargins(.horizontal, readingMargin, for: .scrollContent)
        #endif
        .dayrulePageTitle(list.title, systemImage: list.systemImage, iconTint: list.tint(colors))
        .refreshable {
            await model.syncNow()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // One owner: rows, notice, then Add or selection, then tabs.
            ListBottomChrome(model: model) {
                if selecting {
                    SelectionBarView(
                        count: selectedIds.count,
                        onCancel: exitSelecting,
                        onWhen: {
                            presentWhen(ids: selectedIds.sorted())
                            exitSelecting()
                        },
                        onDeadline: {
                            presentDeadline(ids: selectedIds.sorted())
                            exitSelecting()
                        },
                        onMove: {
                            presentMove(ids: selectedIds.sorted())
                            exitSelecting()
                        },
                        onComplete: completeSelection,
                        onTrash: trashSelection
                    )
                    .transition(bottomChromeTransition)
                } else if listAllowsPinnedAdd(list) {
                    pinnedPaperAdd(list: list, colors: colors)
                        .transition(bottomChromeTransition)
                }
            }
        }
        .dayruleAnimation(Motion.standard, value: selecting)
        .modifier(
            SyncSignInBannerInsetHost(
                model: model,
                colors: colors,
                banner: { syncSignInBanner(colors: colors) }
            )
        )
        // After title / Add / banner insets so they inherit the reading column.
        .environment(\.dayruleReadingMargin, readingMargin)
        #if os(macOS)
        // Mac lists stay on the leading rail. A reading-margin inset here
        // could stick after a sidebar click and shove the title and rows inward.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(colors.bg)
        #endif
        .toolbar {
            // Pushed Browse destinations replace the tab-root toolbar — repeat chrome.
            if isCompact, !phonePath.isEmpty {
                chromeToolbar(colors: colors)
            }
            ToolbarItem(placement: .primaryAction) {
                listActionsMenu(list: list)
            }
            .dayruleHideToolbarGlass()
        }
        // iOS 26 hides `.cancel` on confirmationDialogs; an alert keeps
        // Cancel visible beside Empty Trash.
        .alert(
            "Empty Trash?",
            isPresented: $confirmEmptyTrash
        ) {
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier("list.emptyTrash.cancel")
            Button("Empty Trash", role: .destructive) { emptyTrash() }
                .accessibilityIdentifier("list.emptyTrash.confirm")
        } message: {
            Text("Deletes ^[\(trashCount) item](inflect: true) for good. You can’t undo this after you leave Trash.")
        }
    }

    private func listActionsMenu(list: ListName) -> some View {
        Menu {
            Button {
                model.undoLast()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
            .disabled(!model.store.canUndo)
            Button {
                _ = model.store.redo()
                model.noteEntitiesChanged()
            } label: {
                Label("Redo", systemImage: "arrow.uturn.forward")
            }
            .disabled(!model.store.canRedo)
            if list == .trash {
                Button(role: .destructive) {
                    confirmEmptyTrash = true
                } label: {
                    Label("Empty Trash", systemImage: "trash")
                }
                .accessibilityIdentifier("list.emptyTrash")
                .disabled(rows(for: .trash).isEmpty)
            }
            if list == .done, model.entities.settings.moveToDone == .manually {
                Button {
                    logCompleted()
                } label: {
                    Label("Move to Done now", systemImage: "checkmark.circle")
                }
                .accessibilityIdentifier("list.logCompleted")
            }
        } label: {
            DayruleToolbarGlyph(systemImage: "ellipsis")
        }
        .buttonStyle(.plain)
        .help("List actions")
        // Identifier predates the rename to List actions; UI tests may still use it.
        .accessibilityIdentifier("list.find")
        .accessibilityLabel("List actions")
        .accessibilityInputLabels(["List actions", "Actions", "More"])
    }

    /// Empty list: a quiet glyph, or "Syncing…" only before the first sync has landed
    /// (the 15s poll must not flicker an empty list). With no vault and an error, say
    /// why and offer the way back to sign-in.
    @ViewBuilder
    private func emptyRow(list: ListName) -> some View {
        ListEmptyPlaceholder(
            model: model,
            listTitle: list.title,
            systemImage: listImage(list),
            // First useful beat: empty Inbox says what to do (not a coach-mark tour).
            prompt: list == .inbox ? "Add what’s on your mind" : nil
        ) {
            vaultMissingRow
        }
    }

    @ViewBuilder
    private func scheduledSections(colors: DayruleColors) -> some View {
        let scheduled = cachedScheduled()
        let progress = cachedChecklistProgress()
        let calEvents = model.calendarOverlay.eventsAfter(ctx.today)
        let calByDate = CalendarEvents.groupedByDate(calEvents)
        let dayGroups = scheduled.days.filter { !$0.items.isEmpty }
        let monthGroups = scheduled.months.filter { !$0.items.isEmpty }
        // Days that have calendar events but no scheduled to-dos yet (web pages.tsx).
        let todoDates = Set(dayGroups.map(\.date))
        let calOnlyDates = Array(calByDate.keys.filter { !todoDates.contains($0) }).sorted()
        let daySections: [(date: LocalDate, items: [ListItem])] =
            dayGroups.map { (date: $0.date, items: $0.items) }
            + calOnlyDates.map { (date: $0, items: []) }
        let sortedDays = daySections.sorted { $0.date < $1.date }
        if sortedDays.isEmpty, monthGroups.isEmpty, scheduled.waiting.isEmpty {
            emptyRow(list: .scheduled)
        } else {
            // Flat rows (not `Section` headers): a Section under the page title
            // stacked a system top rule on the page-title hairline (double
            // underline). Day number + “Tomorrow”/weekday still read as headers.
            ForEach(sortedDays, id: \.date) { day in
                let dayCal = calByDate[day.date] ?? []
                scheduledDayHeader(
                    day.date,
                    itemCount: day.items.count + dayCal.count,
                    colors: colors
                )
                ForEach(dayCal) { event in
                    CalendarEventRow(event: event)
                }
                ForEach(day.items, id: \.id) { item in
                    listRow(
                        scheduledRow(item, showDayChip: false, progress: progress),
                        list: .scheduled,
                        colors: colors
                    )
                }
            }
            ForEach(monthGroups, id: \.month) { month in
                DayruleSectionHeader(
                    title: DayruleDateFormat.month(month.month),
                    tone: .accent,
                    style: .caps
                )
                ForEach(month.items, id: \.id) { item in
                    listRow(
                        scheduledRow(item, showDayChip: true, progress: progress),
                        list: .scheduled,
                        colors: colors
                    )
                }
            }
            if !scheduled.waiting.isEmpty {
                DayruleSectionHeader(title: "Waiting", tone: .accent, style: .caps)
                ForEach(scheduled.waiting, id: \.id) { item in
                    listRow(
                        scheduledRow(item, showDayChip: false, progress: progress),
                        list: .scheduled,
                        colors: colors
                    )
                }
            }
        }
    }

    /// Day number + weekday (or "Tomorrow") on one baseline — matches web
    /// `pages.tsx` Scheduled (`text-[17px] font-bold` + secondary). Mac plain
    /// Lists ignore `listRowInsets` on these flat headers, so a figure-space
    /// spacer pushes the digit to the circle / title edge.
    private func scheduledDayHeader(_ date: LocalDate, itemCount: Int, colors: DayruleColors) -> some View {
        let header = DayruleDateFormat.dayHeader(date, today: ctx.today)
        let countLabel = itemCount == 1 ? "1 item" : "\(itemCount) items"
        let tomorrow = header.secondary == "Tomorrow"
        let leading = tomorrow ? "Tomorrow" : header.primary
        let trailing = tomorrow
            ? DayruleDateFormat.dayMonth(date)
            : header.secondary
        return HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                // Mac plain List ignores `listRowInsets` / padding / `Color.clear`
                // on this flat header. A figure-space frame is the spacer that
                // retains width; tuned so digit ink meets the title / circle edge.
                Text(verbatim: "\u{2007}")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: Tokens.macScheduledDayLeading, alignment: .leading)
                    .accessibilityHidden(true)
                Text(leading)
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(colors.accent)
                    .accessibilityAddTraits(.isHeader)
            }
            if let trailing {
                Text(tomorrow ? "· \(trailing)" : trailing)
                    .dayruleMeta()
                    .foregroundStyle(colors.textSecondary)
            }
            Spacer(minLength: 0)
            Text(countLabel)
                .dayruleMeta()
                .foregroundStyle(colors.textSecondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, isCompact ? Tokens.iosCompactListSystemLeading : 0)
        .padding(.trailing, Tokens.rowInset)
        .padding(.top, Tokens.Space.m)
        .padding(.bottom, Tokens.Space.s)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(
            DayrulePaperRowBackground(
                fill: colors.bg,
                hairline: colors.hairline,
                showsHairline: true
            )
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel({
            let day = tomorrow
                ? "Tomorrow, \(DayruleDateFormat.dayMonth(date))"
                : (header.secondary.map { "\(header.primary) \($0)" } ?? header.primary)
            return "\(day), \(countLabel)"
        }())
    }

    private func scheduledRow(
        _ item: ListItem,
        showDayChip: Bool,
        progress: [ID: (done: Int, total: Int)]
    ) -> Row {
        let trailing = scheduledTrailing(for: item, showDayChip: showDayChip)
        if item.isTodo, let t = model.entities.todos[item.id] {
            return todoRow(t, subtitle: nil, trailing: trailing, overdue: false, progress: progress)
        }
        return Row(
            id: item.id,
            title: item.title,
            subtitle: nil,
            isTodo: false,
            status: item.status,
            trailing: trailing
        )
    }

    /// Month-bucket day chip, Tonight, reminder clock, or deadline — Scheduled clarity.
    private func scheduledTrailing(for item: ListItem, showDayChip: Bool) -> TrailingChip? {
        let todo = item.asTodo
        let reminderClock = todo?.reminderAt.flatMap { DayruleDateFormat.clock($0) }
        guard let route = ListChipRouting.scheduled(
            showDayChip: showDayChip,
            isTemplate: todo?.repeat != nil,
            tonight: todo?.tonight == true,
            hasReminderClock: reminderClock != nil,
            hasDeadline: item.deadline != nil
        ) else { return nil }

        switch route {
        case .dayLabel:
            return scheduledDayChip(for: item, action: nil)
        case .sheet(let action):
            switch action {
            case .when:
                if showDayChip {
                    return scheduledDayChip(for: item, action: .when)
                }
                return TrailingChip(systemImage: "moon", label: "Tonight", isOverdue: false, action: .when)
            case .reminder:
                return TrailingChip(
                    systemImage: "clock",
                    label: reminderClock ?? "",
                    isOverdue: false,
                    action: .reminder
                )
            case .deadline:
                guard let deadline = item.deadline else { return nil }
                if Lists.isOverdue(item, ctx) {
                    return TrailingChip(
                        systemImage: "flag",
                        label: DayruleDateFormat.daysPast(deadline, today: ctx.today, word: .overdue),
                        isOverdue: true,
                        action: .deadline
                    )
                }
                return TrailingChip(
                    systemImage: "flag",
                    label: DayruleDateFormat.due(deadline, today: ctx.today),
                    isOverdue: false,
                    action: .deadline
                )
            }
        }
    }

    private func scheduledDayChip(for item: ListItem, action: ListChipAction?) -> TrailingChip? {
        guard let day = Lists.scheduledDate(item) else { return nil }
        let header = DayruleDateFormat.dayHeader(day, today: ctx.today)
        let label = header.secondary == "Tomorrow" ? "Tomorrow" : header.primary
        return TrailingChip(systemImage: "calendar", label: label, isOverdue: false, action: action)
    }

    private var vaultMissingRow: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        return RuledRow(style: .note) {
            VStack(alignment: .leading, spacing: Tokens.Space.m) {
                Text(model.errorMessage ?? "Sign in again")
                    .font(.footnote)
                    .foregroundStyle(colors.deadline)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Sign in") {
                    model.showSignInGate()
                }
                .buttonStyle(.dayruleLink)
                .fontWeight(.semibold)
                .accessibilityIdentifier("list.signInAgain")
            }
            .padding(.vertical, Tokens.Space.s)
        }
    }

    /// Local vault works offline; sync needs a Bearer session (password sign-in).
    @ViewBuilder
    private func syncSignInBanner(colors: DayruleColors) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                    localOnlyStatus(colors: colors)
                    signInToSyncButton
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.m) {
                    localOnlyStatus(colors: colors)
                    Spacer(minLength: Tokens.Space.s)
                    signInToSyncButton
                }
            }
            DisclosureGroup("Why lists stay here") {
                Text("Changes stay here until you sign in with your password. \(model.biometryLabel) unlocks your lists but does not connect to the server.")
                    .font(.footnote)
                    .foregroundStyle(colors.textSecondary)
                    // Mac NavigationSplitView measures this inset at a near-zero
                    // width. Vertical fixedSize then grows the banner to ~1400pt
                    // and the split sticks taller than the window.
                    #if !os(macOS)
                    .fixedSize(horizontal: false, vertical: true)
                    #endif
            }
            .font(.footnote)
            .foregroundStyle(colors.textSecondary)
            .accessibilityIdentifier("list.localOnlyWhy")
        }
        .accessibilityElement(children: .contain)
    }

    private func localOnlyStatus(colors: DayruleColors) -> some View {
        Text("On this device only")
            .font(.body)
            .fontWeight(.semibold)
            .foregroundStyle(colors.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("list.localOnlyStatus")
    }

    private var signInToSyncButton: some View {
        Button("Sign in to sync") {
            model.showSignInGate()
        }
        .buttonStyle(.dayruleLink)
        .accessibilityIdentifier("list.signInToSync")
    }

    @ViewBuilder
    private func backlogSections(colors: DayruleColors) -> some View {
        let main = rows(for: .backlog)
        let parked = rows(for: .notNow)
        if main.isEmpty, parked.isEmpty {
            emptyRow(list: .backlog)
        } else {
            // Each Backlog container is its own sortable group, matching web ItemList.
            ForEach(backlogGroupSections(), id: \.id) { group in
                #if os(iOS)
                #if compiler(>=6.4)
                if #available(iOS 27.0, *) {
                    ForEach(group.rows, id: \.id) { row in
                        reorderableListRow(row, list: .backlog, colors: colors, peers: group.peers)
                    }
                    .reorderable(collectionID: group.id)
                } else {
                    ForEach(group.rows, id: \.id) { row in
                        reorderableListRow(row, list: .backlog, colors: colors, peers: group.peers)
                    }
                    .onMove { source, destination in
                        moveTodos(
                            peers: group.peers,
                            source: source,
                            destination: destination,
                            list: .backlog
                        )
                    }
                    .moveDisabled(selecting)
                }
                #else
                ForEach(group.rows, id: \.id) { row in
                    reorderableListRow(row, list: .backlog, colors: colors, peers: group.peers)
                }
                .onMove { source, destination in
                    moveTodos(
                        peers: group.peers,
                        source: source,
                        destination: destination,
                        list: .backlog
                    )
                }
                .moveDisabled(selecting)
                #endif
                #else
                ForEach(group.rows, id: \.id) { row in
                    reorderableListRow(row, list: .backlog, colors: colors, peers: group.peers)
                }
                .onMove { source, destination in
                    moveTodos(
                        peers: group.peers,
                        source: source,
                        destination: destination,
                        list: .backlog
                    )
                }
                .moveDisabled(selecting)
                #endif
            }
            if !parked.isEmpty {
                let parkedPeers = parked.filter(\.isTodo).map(\.id)
                Section {
                    #if os(iOS)
                    #if compiler(>=6.4)
                    if #available(iOS 27.0, *) {
                        ForEach(parked, id: \.id) { row in
                            reorderableListRow(row, list: .notNow, colors: colors, peers: parkedPeers)
                        }
                        .reorderable(collectionID: Self.notNowReorderCollection)
                    } else {
                        ForEach(parked, id: \.id) { row in
                            reorderableListRow(row, list: .notNow, colors: colors, peers: parkedPeers)
                        }
                        .onMove { source, destination in
                            moveTodos(
                                peers: parkedPeers,
                                source: source,
                                destination: destination,
                                list: .notNow
                            )
                        }
                        .moveDisabled(selecting)
                    }
                    #else
                    ForEach(parked, id: \.id) { row in
                        reorderableListRow(row, list: .notNow, colors: colors, peers: parkedPeers)
                    }
                    .onMove { source, destination in
                        moveTodos(
                            peers: parkedPeers,
                            source: source,
                            destination: destination,
                            list: .notNow
                        )
                    }
                    .moveDisabled(selecting)
                    #endif
                    #else
                    ForEach(parked, id: \.id) { row in
                        reorderableListRow(row, list: .notNow, colors: colors, peers: parkedPeers)
                    }
                    .onMove { source, destination in
                        moveTodos(
                            peers: parkedPeers,
                            source: source,
                            destination: destination,
                            list: .notNow
                        )
                    }
                    .moveDisabled(selecting)
                    #endif
                } header: {
                    DayruleSectionHeader(title: "Not now", tone: .later, style: .caps)
                }
            }
        }
    }

    private func rowModel(_ row: Row, list: ListName) -> TodoRowModel {
        TodoRowModel(
            id: row.id,
            title: row.title,
            // Trash rows get no live checkbox.
            status: row.isTodo && list != .trash ? row.status : nil,
            // Due dates use trailing chips (Today + Inbox); other lists keep subtitles.
            subtitle: (list == .today || list == .inbox) ? nil : row.subtitle,
            subtitleIsOverdue: row.deadlineOverdue,
            hasReminder: row.hasReminder,
            repeats: row.isRepeating,
            hasNotes: row.hasNotes,
            checklist: row.checklist,
            chip: row.trailing.map { trailing in
                TodoRowModel.Chip(
                    label: trailing.label,
                    systemImage: trailing.systemImage,
                    isOverdue: trailing.isOverdue,
                    isInteractive: trailing.action != nil
                )
            },
            openHint: list == .trash ? nil : (row.isTodo ? "Opens to-do" : "Opens project")
        )
    }

    private func rowActions(_ row: Row, list: ListName) -> [RowAction] {
        if list == .trash {
            return [RowAction(name: "Restore") { restore(row.id) }]
        }
        var actions: [RowAction] = []
        if list != .trash, row.isTodo {
            actions.append(RowAction(name: "Select") { beginSelecting(row.id) })
        }
        if !isRepeatTemplate(row) {
            actions += [
                RowAction(name: "When…") { presentWhen(ids: [row.id]) },
                RowAction(name: "Deadline…") { presentDeadline(ids: [row.id]) },
            ]
        }
        actions += [
            RowAction(name: "Tags…") { presentTags(ids: [row.id]) },
        ]
        if row.isTodo {
            actions += [
                RowAction(name: "Move…") { presentMove(ids: [row.id]) },
                RowAction(name: "Repeat…") { presentRepeat(todoId: row.id) },
                RowAction(name: "Reminder…") { presentReminder(todoId: row.id) },
            ]
            actions += ListReorder.moveActions(id: row.id, peers: { reorderPeers(for: row.id, in: list) }) {
                before, after in
                applyTodoReorder(id: row.id, before: before, after: after, list: list, acknowledge: true)
            }
            if canSendTodo(row, in: list) {
                actions += [
                    RowAction(name: "Send to top") { sendTodo(row.id, to: .top, in: list) },
                    RowAction(name: "Send to bottom") { sendTodo(row.id, to: .bottom, in: list) },
                ]
            }
        }
        actions.append(RowAction(name: "Trash") { trash(row.id, title: row.title) })
        return actions
    }

    private func openRow(_ row: Row, list: ListName) {
        guard list != .trash else { return }
        if selecting {
            guard row.isTodo else { return }
            toggleSelected(row.id)
            return
        }
        if !row.isTodo, model.entities.projects[row.id] != nil {
            openProject(row.id)
        } else {
            presentEditor(id: row.id)
        }
    }

    /// Drag / drop reorder for to-do rows (PLAN §6.5; web long-press then drag).
    /// iOS never pairs List `onMove` with row `draggable`: that aborts in UIKit
    /// (`beginReorderingForItemAtIndexPath:cell:`). iOS 27 reorders with
    /// `reorderable()` and keeps `draggable` for sidebar drops. iOS 18–26
    /// reorders with `onMove` and leaves row drag off.
    @ViewBuilder
    private func reorderableListRow(
        _ row: Row,
        list: ListName,
        colors: DayruleColors,
        peers: [ID]
    ) -> some View {
        let canDrag = !selecting && row.isTodo && ListReorder.allowsDrag(in: list) && peers.contains(row.id)
        if canDrag {
            #if os(iOS)
            #if compiler(>=6.4)
            if #available(iOS 27.0, *) {
                listRow(row, list: list, colors: colors)
                    .draggable(row.id) {
                        Text(row.title.isEmpty ? "Untitled" : row.title)
                            .dayruleRowTitle()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(colors.bg)
                            .overlay(Rectangle().strokeBorder(colors.hairline, lineWidth: 1))
                    }
                    .dropDestination(for: String.self) { items, _ in
                        guard let from = items.first else { return false }
                        return dropTodo(dragging: from, onto: row.id, peers: peers, list: list)
                    }
                    .dayrulePaperListRowFill(
                        selected: selecting && selectedIds.contains(row.id),
                        colors: colors
                    )
            } else {
                // Sidebar drops still need a drag payload. `itemProvider`
                // avoids pairing List onMove with row `draggable`.
                listRow(row, list: list, colors: colors)
                    .itemProvider { NSItemProvider(object: row.id as NSString) }
                    .dayrulePaperListRowFill(
                        selected: selecting && selectedIds.contains(row.id),
                        colors: colors
                    )
            }
            #else
            listRow(row, list: list, colors: colors)
                .itemProvider { NSItemProvider(object: row.id as NSString) }
                .dayrulePaperListRowFill(
                    selected: selecting && selectedIds.contains(row.id),
                    colors: colors
                )
            #endif
            #else
            listRow(row, list: list, colors: colors)
                .draggable(row.id) {
                    Text(row.title.isEmpty ? "Untitled" : row.title)
                        .dayruleRowTitle()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(colors.bg)
                        .overlay(Rectangle().strokeBorder(colors.hairline, lineWidth: 1))
                }
                .dropDestination(for: String.self) { items, _ in
                    guard let from = items.first else { return false }
                    return dropTodo(dragging: from, onto: row.id, peers: peers, list: list)
                }
                .dayrulePaperListRowFill(
                    selected: selecting && selectedIds.contains(row.id),
                    colors: colors
                )
            #endif
        } else {
            listRow(row, list: list, colors: colors)
                .moveDisabled(true)
                .dayrulePaperListRowFill(
                    selected: selecting && selectedIds.contains(row.id),
                    colors: colors
                )
        }
    }

    @ViewBuilder
    private func listRow(_ row: Row, list: ListName, colors: DayruleColors) -> some View {
        DayruleTodoRow(
            model: rowModel(row, list: list),
            identifier: "list.todo.\(row.id)",
            onToggle: {
                if selecting, row.isTodo {
                    toggleSelected(row.id)
                } else {
                    toggleComplete(row.id, title: row.title)
                }
            },
            onOpen: { openRow(row, list: list) },
            onChip: chipHandler(for: row),
            isSelected: selecting && selectedIds.contains(row.id),
            selecting: selecting,
            accessibilityActions: rowActions(row, list: list),
            a11yFocus: $a11yFocus,
            a11yFocusValue: a11yFocus
        )
        .equatable()
        .opacity(model.linger.fading.contains(row.id) ? 0 : 1)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if list == .trash {
                Button {
                    restore(row.id)
                } label: {
                    Label("Restore", systemImage: "arrow.uturn.backward")
                }
                .tint(colors.ready)
            } else if row.isTodo, !isRepeatTemplate(row) {
                Button {
                    presentWhen(ids: [row.id])
                } label: {
                    Label("When", systemImage: "calendar")
                }
                .tint(colors.accent)
            }
        }
        .swipeActions(edge: .trailing) {
            if list != .trash, row.isTodo, !selecting {
                Button {
                    beginSelecting(row.id)
                } label: {
                    Label("Select", systemImage: "checkmark.circle")
                }
                .tint(colors.textSecondary)
            }
        }
        .contextMenu {
            rowContextMenu(row, list: list)
        }
        .dayrulePaperListRowFill(
            selected: selecting && selectedIds.contains(row.id),
            colors: colors
        )
    }

    private func chipHandler(for row: Row) -> (() -> Void)? {
        guard let action = row.trailing?.action else { return nil }
        return {
            switch action {
            case .when: presentWhen(ids: [row.id])
            case .deadline: presentDeadline(ids: [row.id])
            case .reminder: presentReminder(todoId: row.id)
            }
        }
    }

    /// Hidden template for a repeating to-do — When / Deadline belong on instances (web TodoEditor).
    private func isRepeatTemplate(_ row: Row) -> Bool {
        guard row.isTodo, let todo = model.entities.todos[row.id] else { return false }
        return todo.repeat != nil
    }

    @ViewBuilder
    private func rowContextMenu(_ row: Row, list: ListName) -> some View {
        if list == .trash {
            Button {
                restore(row.id)
            } label: {
                Label("Restore", systemImage: "arrow.uturn.backward")
            }
        } else {
            Section {
                if !row.isTodo, model.entities.projects[row.id] != nil {
                    Button {
                        openProject(row.id)
                    } label: {
                        Label("Open", systemImage: "arrow.forward.circle")
                    }
                }
                if row.isTodo, let pid = model.entities.todos[row.id]?.projectId {
                    Button {
                        openProject(pid)
                    } label: {
                        Label("Open Project", systemImage: "bookmark")
                    }
                }
                Button {
                    presentEditor(id: row.id)
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                if row.isTodo {
                    Button {
                        beginSelecting(row.id)
                    } label: {
                        Label("Select", systemImage: "checkmark.circle")
                    }
                }
            }
            Section {
                if !isRepeatTemplate(row) {
                    Button {
                        presentWhen(ids: [row.id])
                    } label: {
                        Label("When…", systemImage: "calendar")
                    }
                    Button {
                        presentDeadline(ids: [row.id])
                    } label: {
                        Label("Deadline…", systemImage: "flag")
                    }
                }
                Button {
                    presentTags(ids: [row.id])
                } label: {
                    Label("Tags…", systemImage: "tag")
                }
                if row.isTodo {
                    if !isRepeatTemplate(row) {
                        Button {
                            presentMove(ids: [row.id])
                        } label: {
                            Label("Move…", systemImage: "arrow.right.square")
                        }
                    }
                    Button {
                        presentRepeat(todoId: row.id)
                    } label: {
                        Label("Repeat…", systemImage: "repeat")
                    }
                    if !isRepeatTemplate(row) {
                        Button {
                            presentReminder(todoId: row.id)
                        } label: {
                            Label("Reminder…", systemImage: "bell")
                        }
                    }
                }
            }
            if canSendTodo(row, in: list) {
                let peers = reorderPeers(for: row.id, in: list)
                Section {
                    Button {
                        sendTodo(row.id, to: .top, in: list)
                    } label: {
                        Label("Send to top", systemImage: "arrow.up.to.line")
                    }
                    .disabled(peers.first == row.id)
                    .accessibilityIdentifier("todo.sendToTop")
                    Button {
                        sendTodo(row.id, to: .bottom, in: list)
                    } label: {
                        Label("Send to bottom", systemImage: "arrow.down.to.line")
                    }
                    .disabled(peers.last == row.id)
                    .accessibilityIdentifier("todo.sendToBottom")
                }
            }
            if row.isTodo {
                Section {
                    if row.status == .open {
                        Button {
                            toggleComplete(row.id, title: row.title)
                        } label: {
                            Label("Complete", systemImage: "checkmark.circle")
                        }
                        Button {
                            cancelTodo(row.id, title: row.title)
                        } label: {
                            Label("Cancel", systemImage: "xmark.circle")
                        }
                    } else {
                        Button {
                            toggleComplete(row.id, title: row.title)
                        } label: {
                            Label("Reopen", systemImage: "circle")
                        }
                    }
                    Button {
                        convertTodoToProject(row.id, title: row.title)
                    } label: {
                        Label("Convert to Project", systemImage: "bookmark")
                    }
                }
            }
            Button(role: .destructive) {
                trash(row.id, title: row.title)
            } label: {
                Label("Trash", systemImage: "trash")
            }
        }
    }

    private func convertTodoToProject(_ id: ID, title: String) {
        do {
            let project = try model.store.run("Convert to Project") { d, env in
                try Commands.convertTodoToProject(d, env, todoId: id)
            }
            model.noteEntitiesChanged()
            model.undoNotice("Converted \(title) to a project")
            openProject(project.id)
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    private func openProject(_ id: ID) {
        if isCompact {
            phonePath.append(.project(id))
        } else {
            orgPath = [.project(id)]
        }
    }

    private func openArea(_ id: ID) {
        if isCompact {
            if phoneTab != .browse {
                selectTab(.browse, path: [.area(id)])
            } else {
                phonePath.append(.area(id))
            }
        } else {
            orgPath = [.area(id)]
        }
    }

    private func addProject(areaId: ID? = nil) {
        do {
            let project = try model.store.run("New Project") { d, env in
                try Commands.createProject(d, env, title: "", areaId: areaId)
            }
            model.noteEntitiesChanged()
            openProject(project.id)
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    private func addArea() {
        do {
            let area = try model.store.run("New Area") { d, env in
                try Commands.createArea(d, env, title: "")
            }
            model.noteEntitiesChanged()
            openArea(area.id)
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    /// `keepVisible` holds just-completed rows in place for the linger (PLAN §6.4).
    private var ctx: Lists.Context {
        Lists.Context(today: When.toLocalDate(Date()), keepVisible: model.linger.keepVisible)
    }

    private var counts: Lists.SidebarCounts { cachedSidebarCounts }

    private var trashCount: Int { cachedTrashCount }

    private func refreshSidebarCache() {
        prepareListCache()
        let e = model.entities
        let context = ctx
        cachedSidebarCounts = Lists.sidebarCounts(e, context)
        cachedBrowseTree = Lists.browseTree(e)
        cachedTrashCount = Lists.trashCount(e)
        cachedBacklogCount = Lists.backlogOpenCount(e, context) + Lists.notNowCount(e, context)
        cachedDoneCount = Lists.doneCount(e, context)
    }

    private func prepareListCache() {
        listCache.invalidateIfNeeded(
            epoch: model.entitiesEpoch,
            today: When.toLocalDate(Date()),
            linger: model.linger.ids
        )
    }

    private func cachedChecklistProgress() -> [ID: (done: Int, total: Int)] {
        prepareListCache()
        if let hit = listCache.checklist { return hit }
        let map = Self.checklistProgress(model.entities)
        listCache.checklist = map
        return map
    }

    private func cachedScheduled() -> Lists.ScheduledList {
        prepareListCache()
        if let hit = listCache.scheduled { return hit }
        let scheduled = Lists.scheduled(model.entities, ctx)
        listCache.scheduled = scheduled
        return scheduled
    }

    private func badge(for name: ListName) -> Int? {
        let count: Int
        switch name {
        case .inbox: count = counts.inbox
        case .today: count = counts.today
        case .done, .trash: count = browseCount(for: name) ?? 0
        default: return nil
        }
        return count > 0 ? count : nil
    }

    private func rows(for name: ListName) -> [Row] {
        prepareListCache()
        if let hit = listCache.rows[name] { return hit }
        let built = buildRows(for: name)
        listCache.rows[name] = built
        return built
    }

    private func buildRows(for name: ListName) -> [Row] {
        let progress = cachedChecklistProgress()
        switch name {
        case .inbox:
            return Lists.inbox(model.entities, ctx).map {
                // Trailing due chip (same layout as Today) — a deadline subtitle
                // made Inbox rows taller than Today’s single-line + chip rows.
                todoRow(
                    $0,
                    subtitle: nil,
                    trailing: inboxTrailing(for: $0),
                    overdue: Lists.isOverdue(.todo($0), ctx),
                    progress: progress
                )
            }
        case .today:
            return Lists.today(model.entities, ctx).map {
                let trailing = todayTrailing(for: $0)
                let kind = $0.isTodo ? nil : "Project"
                if $0.isTodo, let t = model.entities.todos[$0.id] {
                    return todoRow(
                        t,
                        subtitle: kind,
                        trailing: trailing,
                        overdue: Lists.isOverdue($0, ctx),
                        progress: progress
                    )
                }
                return Row(
                    id: $0.id,
                    title: $0.title,
                    subtitle: kind,
                    isTodo: false,
                    status: $0.status,
                    deadlineOverdue: Lists.isOverdue($0, ctx),
                    trailing: trailing
                )
            }
        case .scheduled:
            // Prefer `scheduledSections`; this path is unused for phone listDetail.
            return cachedScheduled().days.flatMap { day in
                day.items.map { scheduledRow($0, showDayChip: false, progress: progress) }
            }
        case .backlog:
            return backlogGroupSections().flatMap(\.rows)
        case .notNow:
            let n = Lists.notNow(model.entities, ctx)
            return n.projects.map {
                Row(id: $0.id, title: $0.title, subtitle: "Project", isTodo: false, status: $0.status)
            } + n.todos.map {
                todoRow($0, subtitle: nil, trailing: nil, overdue: false, progress: progress)
            }
        case .done:
            return Lists.doneList(model.entities, ctx).flatMap { day in
                let when = DayruleDateFormat.relative(day.date, today: ctx.today)
                return day.items.map {
                    if $0.isTodo, let t = model.entities.todos[$0.id] {
                        return todoRow(t, subtitle: when, trailing: nil, overdue: false, progress: progress)
                    }
                    return Row(id: $0.id, title: $0.title, subtitle: when, isTodo: false, status: $0.status)
                }
            }
        case .trash:
            let t = Lists.trash(model.entities)
            return t.areas.map {
                Row(id: $0.id, title: $0.title, subtitle: "Area", isTodo: false, status: .open)
            } + t.items.map {
                if $0.isTodo, let todo = model.entities.todos[$0.id] {
                    return todoRow(todo, subtitle: nil, trailing: nil, overdue: false, progress: progress)
                }
                return Row(id: $0.id, title: $0.title, subtitle: nil, isTodo: $0.isTodo, status: $0.status)
            }
        }
    }

    /// One pass over checklist items for a list snapshot (avoids per-row filters).
    private static func checklistProgress(_ e: Entities) -> [ID: (done: Int, total: Int)] {
        var map: [ID: (done: Int, total: Int)] = [:]
        map.reserveCapacity(min(e.checklistItems.count, e.todos.count))
        for item in e.checklistItems.values {
            var entry = map[item.todoId, default: (done: 0, total: 0)]
            entry.total += 1
            if item.done { entry.done += 1 }
            map[item.todoId] = entry
        }
        return map
    }

    private func todayTrailing(for item: ListItem) -> TrailingChip? {
        // Deadline past → flag + “overdue” (matches sidebar badge). Past When
        // alone → clock + “late” (web TodoRow / 80c310b).
        if Lists.isOverdue(item, ctx), let deadline = item.deadline {
            return TrailingChip(
                systemImage: "flag",
                label: DayruleDateFormat.daysPast(deadline, today: ctx.today, word: .overdue),
                isOverdue: true,
                action: .deadline
            )
        }
        if let start = item.startDate, start < ctx.today {
            return TrailingChip(
                systemImage: "clock",
                label: DayruleDateFormat.daysPast(start, today: ctx.today, word: .late),
                isOverdue: false,
                action: .when
            )
        }
        if item.startDate == ctx.today || item.deadline == ctx.today {
            let action = ListChipRouting.today(
                deadlineOverdue: false,
                startLate: false,
                startIsToday: item.startDate == ctx.today,
                deadlineIsToday: item.deadline == ctx.today,
                hasDeadline: item.deadline != nil
            )
            return TrailingChip(systemImage: "calendar", label: "Today", isOverdue: false, action: action)
        }
        if item.deadline != nil {
            return TrailingChip(
                systemImage: "calendar",
                label: "Today",
                isOverdue: false,
                action: ListChipRouting.today(
                    deadlineOverdue: false,
                    startLate: false,
                    startIsToday: false,
                    deadlineIsToday: false,
                    hasDeadline: true
                )
            )
        }
        return TrailingChip(
            systemImage: "calendar",
            label: "Today",
            isOverdue: false,
            action: ListChipRouting.today(
                deadlineOverdue: false,
                startLate: false,
                startIsToday: false,
                deadlineIsToday: false,
                hasDeadline: false
            )
        )
    }

    /// Inbox: only show a chip when there is a due date (no perpetual “Today”).
    private func inboxTrailing(for todo: Todo) -> TrailingChip? {
        guard let deadline = todo.deadline else { return nil }
        let overdue = Lists.isOverdue(.todo(todo), ctx)
        if overdue {
            return TrailingChip(
                systemImage: "flag",
                label: DayruleDateFormat.daysPast(deadline, today: ctx.today, word: .overdue),
                isOverdue: true,
                action: ListChipRouting.inboxDeadline(isOverdue: true)
            )
        }
        return TrailingChip(
            systemImage: "calendar",
            label: DayruleDateFormat.due(deadline, today: ctx.today),
            isOverdue: false,
            action: ListChipRouting.inboxDeadline(isOverdue: false)
        )
    }

    private func todoRow(
        _ todo: Todo,
        subtitle: String?,
        trailing: TrailingChip?,
        overdue: Bool,
        progress: [ID: (done: Int, total: Int)]
    ) -> Row {
        let checklist = progress[todo.id]
        return Row(
            id: todo.id,
            title: todo.title.isEmpty ? "Untitled" : todo.title,
            subtitle: subtitle,
            isTodo: true,
            status: todo.status,
            deadlineOverdue: overdue,
            hasReminder: todo.reminderAt != nil,
            isRepeating: todo.repeat != nil || todo.repeatTemplateId != nil,
            hasNotes: !todo.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            checklist: checklist.flatMap { $0.total > 0 ? $0 : nil },
            trailing: trailing
        )
    }

    private func addTodo(to list: ListName, title raw: String, when chip: AddWhenChoice? = nil) {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        // Use the list on screen, not `selection` — on phone those can diverge.
        do {
            _ = try model.store.run("Add") { d, env -> Todo in
                let captured: (todo: Todo, appliedWhen: Bool)
                switch list {
                case .today:
                    captured = try Commands.createTodoFromCapture(
                        d, env, rawTitle: title, placement: .today
                    )
                case .backlog:
                    captured = try Commands.createTodoFromCapture(
                        d, env, rawTitle: title, placement: .ready
                    )
                case .scheduled:
                    captured = try Commands.createTodoFromCapture(
                        d, env, rawTitle: title, placement: .ready
                    )
                    if !captured.appliedWhen, chip == nil {
                        // No title When and no chip — default tomorrow (chips
                        // cover Today / Backlog / Not now without a sheet).
                        let tomorrow = When.addLocalDays(env.today, 1)
                        try Commands.setWhen(d, env, ids: [captured.todo.id], when: .date(tomorrow))
                    }
                default:
                    captured = try Commands.createTodoFromCapture(
                        d, env, rawTitle: title, placement: .inbox
                    )
                }
                if let chip, !captured.appliedWhen {
                    try Commands.setWhen(
                        d, env,
                        ids: [captured.todo.id],
                        when: chip.commandsWhen(today: env.today)
                    )
                }
                return captured.todo
            }
            addDrafts.clear(list)
            model.noteEntitiesChanged()
            model.feedbackAdd()
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    private func reorderPeers(for id: ID, in list: ListName) -> [ID] {
        if list == .backlog {
            // Web Backlog ItemList sorts each container on its own; a flattened
            // peer list would send a project to-do past loose or area rows.
            let groups = cachedBacklogPeerGroups()
            return ListReorder.peers(containing: id, in: groups)
        }
        return rows(for: list).filter(\.isTodo).map(\.id)
    }

    private func canSendTodo(_ row: Row, in list: ListName) -> Bool {
        let peers = reorderPeers(for: row.id, in: list)
        return !selecting && row.isTodo && ListReorder.allowsDrag(in: list)
            && peers.count > 1 && peers.contains(row.id)
    }

    private func sendTodo(_ id: ID, to edge: ListReorder.ListEdge, in list: ListName) {
        guard !selecting, ListReorder.allowsDrag(in: list),
              let neighbours = ListReorder.neighbours(
                  peers: reorderPeers(for: id, in: list),
                  id: id,
                  to: edge
              )
        else { return }
        applyTodoReorder(
            id: id,
            before: neighbours.before,
            after: neighbours.after,
            list: list,
            acknowledge: true
        )
    }

    private func moveTodos(peers: [ID], source: IndexSet, destination: Int, list: ListName) {
        guard !selecting, ListReorder.allowsDrag(in: list),
              let neighbours = ListReorder.neighbours(
                  peers: peers,
                  source: source,
                  destination: destination
              )
        else { return }
        applyTodoReorder(
            id: neighbours.id,
            before: neighbours.before,
            after: neighbours.after,
            list: list
        )
    }

    #if os(iOS)
    private static let notNowReorderCollection = "notNow"

    private struct IOSListReorderAvailability: ViewModifier {
        var enabled: Bool
        var grouped: Bool
        var move: (_ sources: [ID], _ collection: String?, _ before: ID?, _ atEnd: Bool) -> Void

        func body(content: Content) -> some View {
            #if compiler(>=6.4)
            if #available(iOS 27.0, *) {
                if grouped {
                    content.modifier(IOSGroupedListReorderContainer(enabled: enabled, move: move))
                } else {
                    content.modifier(IOSListReorderContainer(enabled: enabled) { sources, before, atEnd in
                        move(sources, nil, before, atEnd)
                    })
                }
            } else {
                content
            }
            #else
            content
            #endif
        }
    }

    #if compiler(>=6.4)
    @available(iOS 27.0, *)
    private struct IOSListReorderContainer: ViewModifier {
        var enabled: Bool
        var move: (_ sources: [ID], _ before: ID?, _ atEnd: Bool) -> Void

        func body(content: Content) -> some View {
            content.reorderContainer(for: Row.self, itemID: \.id, isEnabled: enabled) { difference in
                switch difference.destination.position {
                case .before(let onto):
                    move(difference.sources, onto, false)
                case .end:
                    move(difference.sources, nil, true)
                }
            }
        }
    }

    @available(iOS 27.0, *)
    private struct IOSGroupedListReorderContainer: ViewModifier {
        var enabled: Bool
        var move: (_ sources: [ID], _ collection: String?, _ before: ID?, _ atEnd: Bool) -> Void

        func body(content: Content) -> some View {
            content.reorderContainer(for: Row.self, itemID: \.id, in: String.self, isEnabled: enabled) { difference in
                switch difference.destination.position {
                case .before(let onto):
                    move(difference.sources, difference.destination.collectionID, onto, false)
                case .end:
                    move(difference.sources, difference.destination.collectionID, nil, true)
                }
            }
        }
    }
    #endif

    private func applyGroupedListReorder(
        sources: [ID],
        collection: String?,
        before onto: ID?,
        atEnd: Bool
    ) {
        guard let id = sources.first, let collection else { return }
        if collection == Self.notNowReorderCollection {
            let peers = rows(for: .notNow).filter(\.isTodo).map(\.id)
            guard peers.contains(id) else { return }
            applyListReorder(sources: sources, before: onto, atEnd: atEnd, peers: peers, list: .notNow)
            return
        }
        guard let group = backlogGroupSections().first(where: { $0.id == collection }),
              group.peers.contains(id)
        else { return }
        applyListReorder(sources: sources, before: onto, atEnd: atEnd, peers: group.peers, list: .backlog)
    }

    private func applyListReorder(
        sources: [ID],
        before onto: ID?,
        atEnd: Bool,
        peers: [ID],
        list: ListName
    ) {
        guard !selecting, ListReorder.allowsDrag(in: list),
              let id = sources.first,
              let neighbours = ListReorder.neighbours(
                peers: peers,
                dragging: id,
                before: onto,
                atEnd: atEnd
              )
        else { return }
        applyTodoReorder(
            id: id,
            before: neighbours.before,
            after: neighbours.after,
            list: list
        )
    }
    #endif

    @discardableResult
    private func dropTodo(dragging: ID, onto: ID, peers: [ID], list: ListName) -> Bool {
        guard !selecting, ListReorder.allowsDrag(in: list),
              let neighbours = ListReorder.neighbours(peers: peers, dragging: dragging, onto: onto)
        else { return false }
        applyTodoReorder(id: dragging, before: neighbours.before, after: neighbours.after, list: list)
        return true
    }

    private func applyTodoReorder(
        id: ID,
        before: ID?,
        after: ID?,
        list: ListName,
        acknowledge: Bool = false
    ) {
        let snapshot = model.entities
        do {
            try model.store.run("Reorder") { d, env in
                try Commands.reorder(
                    d,
                    env,
                    collection: .todos,
                    id: id,
                    field: ListReorder.orderField(for: list),
                    before: before,
                    after: after
                )
            }
            guard model.entities != snapshot else { return }
            model.noteEntitiesChanged()
            // Native list drag already supplies a drop haptic on iOS.
            if acknowledge {
                model.feedbackReorder()
            }
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    private func beginSelecting(_ id: ID) {
        selecting = true
        selectedIds = [id]
        AccessibilityNotification.Announcement("1 selected").post()
    }

    private func exitSelecting() {
        guard selecting || !selectedIds.isEmpty else { return }
        selecting = false
        selectedIds = []
    }

    private func toggleSelected(_ id: ID) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
        if selectedIds.isEmpty {
            selecting = false
        }
        let n = selectedIds.count
        AccessibilityNotification.Announcement(n == 0 ? "Selection cleared" : "\(n) selected").post()
    }

    private func completeSelection() {
        let ids = Array(selectedIds)
        let completing = ids.filter { model.isOpenItem($0) }
        guard !completing.isEmpty else { return }
        let openBefore = model.openWorkCount(in: activeList)
        let before = model.entities
        model.store.run("Complete") { d, env in
            Commands.setStatus(d, env, ids: completing, status: .completed)
        }
        guard model.entities != before else { return }
        for id in completing { model.linger.hold(id) }
        model.noteEntitiesChanged()
        model.feedbackCompleted(list: activeList, openBefore: openBefore, source: "completeSelection")
        model.undoNotice(completing.count == 1 ? "Completed 1 to-do" : "Completed \(completing.count) to-dos")
        exitSelecting()
    }

    private func trashSelection() {
        let ids = Array(selectedIds)
        guard !ids.isEmpty else { return }
        let before = model.entities
        model.store.run("Trash") { d, env in
            Commands.trashItems(d, env, ids: ids)
        }
        guard model.entities != before else { return }
        model.noteEntitiesChanged()
        model.feedbackTrash()
        model.undoNotice(ids.count == 1 ? "Moved 1 to-do to Trash" : "Moved \(ids.count) to-dos to Trash")
        exitSelecting()
    }

    private func toggleComplete(_ id: ID, title: String) {
        let open = model.entities.todos[id]?.status == .open
            || model.entities.projects[id]?.status == .open
        let status: Status = open ? .completed : .open
        let openBefore = model.openWorkCount(in: activeList)
        let before = model.entities
        model.store.run(status == .completed ? "Complete" : "Reopen") { d, env in
            Commands.setStatus(d, env, ids: [id], status: status)
        }
        guard model.entities != before else { return }
        // Hold the row so the pop and tick are seen before it folds away (PLAN §6.4).
        if status == .completed {
            model.linger.hold(id)
        } else {
            model.linger.release(id)
        }
        model.noteEntitiesChanged()
        if status == .completed {
            model.feedbackCompleted(list: activeList, openBefore: openBefore)
            // The notice also announces it: the linger is too short for VoiceOver (PLAN §6.7).
            model.undoNotice("Completed \(title)")
        } else {
            model.feedbackReopen()
        }
    }

    private func cancelTodo(_ id: ID, title: String) {
        model.store.run("Cancel") { d, env in
            Commands.setStatus(d, env, ids: [id], status: .canceled)
        }
        model.linger.hold(id)
        model.noteEntitiesChanged()
        model.undoNotice("Canceled \(title)")
    }

    private func trash(_ id: ID, title: String) {
        let before = model.entities
        model.store.run("Trash") { d, env in
            Commands.trashItems(d, env, ids: [id])
        }
        guard model.entities != before else { return }
        model.noteEntitiesChanged()
        model.feedbackTrash()
        model.undoNotice("Moved \(title) to Trash")
    }

    private func restore(_ id: ID) {
        let before = model.entities
        model.store.run("Restore") { d, env in
            Commands.restoreItems(d, env, ids: [id])
        }
        guard model.entities != before else { return }
        model.noteEntitiesChanged()
        model.feedbackRestore()
    }

    private func emptyTrash() {
        model.store.run("Empty Trash") { d, _ in
            Commands.emptyTrash(d)
        }
        model.noteEntitiesChanged()
        model.undoNotice("Emptied Trash")
    }

    private func logCompleted() {
        model.moveToDoneNow()
        model.undoNotice("Moved completed to-dos to Done")
    }

    private func applyPendingFind() {
        guard let result = pendingFind else { return }
        pendingFind = nil
        applyFind(result)
    }

    private func applyFind(_ result: Find.Result) {
        switch result.destination {
        case .list(let name):
            selection = name
            orgPath = []
            if isCompact { navigatePhone(to: name) }
        case .todo(let id, let home):
            selection = home
            orgPath = []
            if isCompact { navigatePhone(to: home) }
            presentEditor(id: id)
        case .project(let id):
            orgPath = isCompact ? [] : [.project(id)]
            if isCompact {
                selectTab(.browse, path: [.project(id)])
            }
        case .area(let id):
            orgPath = isCompact ? [] : [.area(id)]
            if isCompact {
                selectTab(.browse, path: [.area(id)])
            }
        }
    }

    private func navigatePhone(to name: ListName) {
        if let tab = PhoneTab.tab(for: name) {
            selectTab(tab)
        } else {
            // Not now lives inside Backlog on phone.
            let dest: ListName = name == .notNow ? .backlog : name
            selectTab(.browse, path: [.list(dest)])
        }
    }

    private func containerLabel(_ c: Lists.Container) -> String? {
        switch c {
        case .none: nil
        case .area(let a): a.title
        case .project(let p): p.title
        }
    }

    private struct BacklogGroupSection: Identifiable {
        var id: String
        var peers: [ID]
        var rows: [Row]
    }

    private func backlogGroupSections() -> [BacklogGroupSection] {
        prepareListCache()
        if let hit = listCache.backlogGroups { return hit }
        let progress = cachedChecklistProgress()
        let groups = Lists.backlog(model.entities, ctx).map { group in
            let rows = group.todos.map {
                todoRow(
                    $0,
                    subtitle: containerLabel(group.container),
                    trailing: nil,
                    overdue: false,
                    progress: progress
                )
            }
            return BacklogGroupSection(
                id: backlogGroupKey(group.container),
                peers: rows.map(\.id),
                rows: rows
            )
        }
        listCache.backlogGroups = groups
        listCache.backlogPeerGroups = groups.map(\.peers)
        return groups
    }

    private func cachedBacklogPeerGroups() -> [[ID]] {
        if let hit = listCache.backlogPeerGroups { return hit }
        return backlogGroupSections().map(\.peers)
    }

    private func backlogGroupKey(_ container: Lists.Container) -> String {
        switch container {
        case .none: "none"
        case .area(let area): "a:\(area.id)"
        case .project(let project): "p:\(project.id)"
        }
    }

    private struct TrailingChip: Equatable {
        var systemImage: String
        var label: String
        var isOverdue: Bool
        /// `nil` keeps the chip visible without opening a sheet (month-bucket templates).
        var action: ListChipAction?
    }

    private struct Row: Identifiable {
        var id: ID
        var title: String
        var subtitle: String?
        var isTodo: Bool
        var status: Status
        var deadlineOverdue: Bool = false
        var hasReminder: Bool = false
        var isRepeating: Bool = false
        var hasNotes: Bool = false
        var checklist: (done: Int, total: Int)?
        var trailing: TrailingChip?
    }

    /// Generation-keyed list snapshots. Filling a miss during `body` is safe
    /// because this object is not observed; Observation still invalidates on
    /// `entitiesEpoch` / linger, and the next read rebuilds.
    private final class ListRenderCache {
        var epoch = -1
        var today: LocalDate = ""
        var linger: Set<ID> = []
        var checklist: [ID: (done: Int, total: Int)]?
        var rows: [ListName: [Row]] = [:]
        var scheduled: Lists.ScheduledList?
        var backlogGroups: [BacklogGroupSection]?
        var backlogPeerGroups: [[ID]]?

        func invalidateIfNeeded(epoch: Int, today: LocalDate, linger: Set<ID>) {
            if self.epoch == epoch, self.today == today, self.linger == linger { return }
            self.epoch = epoch
            self.today = today
            self.linger = linger
            checklist = nil
            rows = [:]
            scheduled = nil
            backlogGroups = nil
            backlogPeerGroups = nil
        }
    }
}

/// List sign-in banner host; the browser shell does not read `needsServerSignIn`.
private struct SyncSignInBannerInsetHost<Banner: View>: ViewModifier {
    @Bindable var model: AppModel
    var colors: DayruleColors
    @ViewBuilder var banner: () -> Banner

    func body(content: Content) -> some View {
        content.modifier(
            SyncSignInBannerInset(
                isPresented: model.needsServerSignIn,
                colors: colors,
                banner: banner
            )
        )
    }
}

/// Project / area Add (+ heading) drafts owned outside Mac wake remount.
@Observable
@MainActor
final class OrgDetailDrafts {
    private var projectTitles: [ID: String] = [:]
    private var projectHeadingTitles: [ID: [ID: String]] = [:]
    private var areaTitles: [ID: String] = [:]

    func projectTitle(for id: ID) -> String {
        projectTitles[id] ?? ""
    }

    func setProjectTitle(_ value: String, for id: ID) {
        if value.isEmpty {
            projectTitles[id] = nil
        } else {
            projectTitles[id] = value
        }
    }

    func clearProjectTitle(_ id: ID) {
        projectTitles[id] = nil
    }

    func projectTitleBinding(for id: ID) -> Binding<String> {
        Binding(
            get: { self.projectTitle(for: id) },
            set: { self.setProjectTitle($0, for: id) }
        )
    }

    func headingTitle(projectId: ID, headingId: ID) -> String {
        projectHeadingTitles[projectId]?[headingId] ?? ""
    }

    func setHeadingTitle(_ value: String, projectId: ID, headingId: ID) {
        var nested = projectHeadingTitles[projectId] ?? [:]
        if value.isEmpty {
            nested[headingId] = nil
        } else {
            nested[headingId] = value
        }
        if nested.isEmpty {
            projectHeadingTitles[projectId] = nil
        } else {
            projectHeadingTitles[projectId] = nested
        }
    }

    func headingTitleBinding(projectId: ID, headingId: ID) -> Binding<String> {
        Binding(
            get: { self.headingTitle(projectId: projectId, headingId: headingId) },
            set: { self.setHeadingTitle($0, projectId: projectId, headingId: headingId) }
        )
    }

    func areaTitle(for id: ID) -> String {
        areaTitles[id] ?? ""
    }

    func setAreaTitle(_ value: String, for id: ID) {
        if value.isEmpty {
            areaTitles[id] = nil
        } else {
            areaTitles[id] = value
        }
    }

    func clearAreaTitle(_ id: ID) {
        areaTitles[id] = nil
    }

    func areaTitleBinding(for id: ID) -> Binding<String> {
        Binding(
            get: { self.areaTitle(for: id) },
            set: { self.setAreaTitle($0, for: id) }
        )
    }
}

/// Per-list Add drafts. Observed only by `PinnedListAddBar` so keystrokes don’t
/// invalidate `ListsBrowserView` and re-run list selectors (perf review #1).
@Observable
@MainActor
final class ListAddDrafts {
    private var titles: [ListName: String] = [:]

    func title(for list: ListName) -> String {
        titles[list] ?? ""
    }

    func setTitle(_ value: String, for list: ListName) {
        if value.isEmpty {
            titles[list] = nil
        } else {
            titles[list] = value
        }
    }

    func clear(_ list: ListName) {
        titles[list] = nil
    }

    func binding(for list: ListName) -> Binding<String> {
        Binding(
            get: { self.title(for: list) },
            set: { self.setTitle($0, for: list) }
        )
    }
}

/// List-scoped draft Observation bridge into `PinnedPaperAddBar` (decision 64 / 76).
private struct PinnedListAddBar: View {
    @Bindable var drafts: ListAddDrafts
    var list: ListName
    var colors: DayruleColors
    var focusNonce: Int
    var seedWhen: AddWhenChoice?
    var keepFocusAfterSubmit: Bool
    var onWhenChipChange: (() -> Void)? = nil
    var onSubmit: (String, AddWhenChoice?) -> Void

    var body: some View {
        PinnedPaperAddBar(
            title: drafts.binding(for: list),
            colors: colors,
            focusNonce: focusNonce,
            seedWhen: seedWhen,
            keepFocusAfterSubmit: keepFocusAfterSubmit,
            onSubmit: { title, when in
                onSubmit(title, when)
            },
            onWhenChipChange: onWhenChipChange
        )
    }
}

/// Arrow keys walk areas and projects. While a list is open, `List(selection:)`
/// already moves between lists, so this stays off to avoid a double step.
private struct SidebarKeyboardMoveModifier: ViewModifier {
    var enabled: Bool
    var move: (Int) -> Void

    func body(content: Content) -> some View {
        if enabled {
            #if os(macOS)
            content.onMoveCommand { direction in
                switch direction {
                case .up: move(-1)
                case .down: move(1)
                default: break
                }
            }
            #else
            content
                .onKeyPress(.upArrow) {
                    move(-1)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    move(1)
                    return .handled
                }
            #endif
        } else {
            content
        }
    }
}

