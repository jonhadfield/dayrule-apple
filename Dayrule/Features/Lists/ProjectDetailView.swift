import SwiftUI

/// Project page with headings and nested to-dos (web `ProjectPage`, M5).
struct ProjectDetailView: View {
    @Bindable var model: AppModel
    let projectId: ID
    /// Opens a newly converted project (list shell owns navigation).
    var onOpenProject: ((ID) -> Void)? = nil
    /// Owned by the list shell so Mac wake remount does not clear Add drafts.
    @Bindable var orgDrafts: OrgDetailDrafts
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dayruleLeadingListRail) private var leadingListRail
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var editTarget: EditTarget?
    @State private var headingTarget: EditTarget?
    @State private var whenTarget: WhenTarget?
    @State private var deadlineTarget: WhenTarget?
    @State private var tagTarget: WhenTarget?
    @State private var moveTarget: WhenTarget?
    @State private var moveProjectPresented = false
    @State private var repeatTarget: EditTarget?
    @State private var reminderTarget: EditTarget?
    @FocusState private var titleFocused: Bool
    @FocusState private var notesFocused: Bool
    @State private var detailWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var checkboxDiameter: CGFloat = 20
    @AccessibilityFocusState private var a11yFocus: DayruleA11yFocus?
    @State private var restoreA11yTo: DayruleA11yFocus?

    private struct EditTarget: Identifiable {
        var id: ID
    }

    private struct WhenTarget: Identifiable {
        var id: String { ids.joined(separator: ",") }
        var ids: [ID]
    }

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var readingMargin: CGFloat {
        Tokens.readingMargin(
            width: detailWidth,
            compact: isCompact,
            leadingRail: leadingListRail
        )
    }

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        let ctx = ctx
        let view = Lists.projectView(model.entities, projectId, ctx)
        let title = displayTitle(view?.project.title)
        List {
            if let view {
                projectOverview(
                    project: view.project,
                    progress: Lists.projectProgress(model.entities, projectId),
                    colors: colors
                )

                let loosePeers = view.todos.map(\.id)
                #if os(iOS)
                #if compiler(>=6.4)
                if #available(iOS 27.0, *) {
                    ForEach(view.todos, id: \.id) { todo in
                        reorderableTodoRow(todo, ctx: ctx, colors: colors, peers: loosePeers)
                    }
                    .reorderable(collectionID: Self.looseReorderCollection)
                } else {
                    ForEach(view.todos, id: \.id) { todo in
                        reorderableTodoRow(todo, ctx: ctx, colors: colors, peers: loosePeers)
                    }
                    .onMove { source, destination in
                        moveTodos(peers: loosePeers, source: source, destination: destination)
                    }
                }
                #else
                ForEach(view.todos, id: \.id) { todo in
                    reorderableTodoRow(todo, ctx: ctx, colors: colors, peers: loosePeers)
                }
                .onMove { source, destination in
                    moveTodos(peers: loosePeers, source: source, destination: destination)
                }
                #endif
                #else
                ForEach(view.todos, id: \.id) { todo in
                    reorderableTodoRow(todo, ctx: ctx, colors: colors, peers: loosePeers)
                }
                .onMove { source, destination in
                    moveTodos(peers: loosePeers, source: source, destination: destination)
                }
                #endif

                ForEach(view.headings, id: \.heading.id) { group in
                    let peers = group.todos.map(\.id)
                    Section {
                        #if os(iOS)
                        #if compiler(>=6.4)
                        if #available(iOS 27.0, *) {
                            ForEach(group.todos, id: \.id) { todo in
                                reorderableTodoRow(todo, ctx: ctx, colors: colors, peers: peers)
                            }
                            .reorderable(collectionID: group.heading.id)
                        } else {
                            ForEach(group.todos, id: \.id) { todo in
                                reorderableTodoRow(todo, ctx: ctx, colors: colors, peers: peers)
                            }
                            .onMove { source, destination in
                                moveTodos(peers: peers, source: source, destination: destination)
                            }
                        }
                        #else
                        ForEach(group.todos, id: \.id) { todo in
                            reorderableTodoRow(todo, ctx: ctx, colors: colors, peers: peers)
                        }
                        .onMove { source, destination in
                            moveTodos(peers: peers, source: source, destination: destination)
                        }
                        #endif
                        #else
                        ForEach(group.todos, id: \.id) { todo in
                            reorderableTodoRow(todo, ctx: ctx, colors: colors, peers: peers)
                        }
                        .onMove { source, destination in
                            moveTodos(peers: peers, source: source, destination: destination)
                        }
                        #endif
                        addRow(
                            headingId: group.heading.id,
                            draft: orgDrafts.headingTitleBinding(
                                projectId: projectId,
                                headingId: group.heading.id
                            )
                        )
                    } header: {
                        Button {
                            noteA11yRestore(.detailActions)
                            headingTarget = EditTarget(id: group.heading.id)
                        } label: {
                            DayruleSectionHeader(title: group.heading.title, tone: .accent, style: .serif)
                        }
                        .buttonStyle(.dayruleRow)
                        .listRowInsets(EdgeInsets())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHint("Rename, convert, archive or delete heading")
                        .accessibilityIdentifier("project.heading.\(group.heading.id)")
                        .contextMenu {
                            Button {
                                convertHeadingToProject(group.heading.id, title: group.heading.title)
                            } label: {
                                Label("Convert to Project", systemImage: "bookmark")
                            }
                        }
                    }
                }
            } else {
                // Shown only until the pop below lands (project trashed or deleted elsewhere).
                DayruleEmptyState(systemImage: "bookmark", accessibilityLabel: "Project not found")
            }
        }
        .listStyle(.plain)
        #if os(iOS)
        .modifier(IOSProjectReorderAvailability(enabled: true) { sources, collection, before, atEnd in
            applyProjectReorder(sources: sources, collection: collection, before: before, atEnd: atEnd)
        })
        #endif
        .dayrulePaperList(macScrollFill: colors.sidebar)
        .scrollContentBackground(.hidden)
        .background(colors.bg)
        .navigationTitle(title)
        .dayruleListNavChrome(colors: colors)
        #if !os(macOS)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            detailWidth = width
        }
        .contentMargins(.horizontal, readingMargin, for: .scrollContent)
        #endif
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ListBottomChrome(model: model) {
                if view != nil {
                    PinnedPaperAddBar(
                        title: orgDrafts.projectTitleBinding(for: projectId),
                        colors: colors,
                        fieldIdentifier: "project.addField",
                        buttonIdentifier: "project.addButton",
                        onSubmit: { _, when in
                            addTodo(
                                headingId: nil,
                                draft: orgDrafts.projectTitleBinding(for: projectId),
                                when: when
                            )
                        },
                        onWhenChipChange: { model.feedbackSelection(source: "addChip") }
                    )
                }
            }
        }
        .dayruleEditablePageTitle(
            text: projectTitleBinding,
            prompt: "New Project",
            accessibilityLabel: "Project title",
            identifier: "project.title",
            focused: $titleFocused
        )
        .environment(\.dayruleReadingMargin, readingMargin)
        #if os(macOS)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(colors.bg)
        #endif
        .onAppear {
            if (view?.project.title ?? "").isEmpty {
                titleFocused = true
            }
        }
        .onChange(of: view == nil, initial: true) { _, missing in
            if missing {
                dismiss()
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { addHeading() } label: {
                        Label("Add Heading", systemImage: "text.badge.plus")
                    }
                    .accessibilityIdentifier("project.addHeading")
                    Button { editTarget = EditTarget(id: projectId) } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    .accessibilityIdentifier("project.edit")
                    Button {
                        toggleProjectComplete(title: title)
                    } label: {
                        if view?.project.status == .open {
                            Label("Complete Project", systemImage: "checkmark.circle")
                        } else {
                            Label("Reopen Project", systemImage: "arrow.uturn.backward.circle")
                        }
                    }
                    .accessibilityIdentifier("project.toggleComplete")
                    Button {
                        parkProject(title: title)
                    } label: {
                        Label("Not now", systemImage: "hourglass")
                    }
                    .accessibilityIdentifier("project.notNow")
                    .accessibilityInputLabels(["Not now", "Move to Not now"])
                    Button {
                        convertToTodo(title: title)
                    } label: {
                        Label("Convert to To-Do", systemImage: "checklist")
                    }
                    .accessibilityIdentifier("project.convertToTodo")
                    Button {
                        noteA11yRestore(.detailActions)

                        moveProjectPresented = true
                    } label: {
                        Label("Move…", systemImage: "arrow.right.square")
                    }
                    .accessibilityIdentifier("project.move")
                    Divider()
                    Button { model.undoLast() } label: {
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
                    Divider()
                    Button(role: .destructive) {
                        trashProject(title: title)
                    } label: {
                        Label("Move to Trash", systemImage: "trash")
                    }
                    .accessibilityIdentifier("project.trash")
                } label: {
                    DayruleToolbarGlyph(systemImage: "ellipsis")
                }
                .buttonStyle(.plain)
                .help("Project actions")
                .accessibilityLabel("Project actions")
                .accessibilityInputLabels(["Project actions", "Actions", "More"])
                .accessibilityIdentifier("project.actions")
                .accessibilityFocused($a11yFocus, equals: .detailActions)
            }
            .dayruleHideToolbarGlass()
        }
        .sheet(item: sheetEditTarget, onDismiss: flushA11yRestore) { target in
            ItemEditorSheet(model: model, id: target.id)
        }
        #if os(iOS)
        .fullScreenCover(item: coverEditTarget, onDismiss: flushA11yRestore) { target in
            ItemEditorSheet(model: model, id: target.id)
        }
        #endif
        .sheet(item: $headingTarget, onDismiss: flushA11yRestore) { target in
            HeadingSheetView(model: model, headingId: target.id) { id in
                onOpenProject?(id)
            }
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
        .sheet(isPresented: $moveProjectPresented, onDismiss: flushA11yRestore) {
            MoveProjectSheetView(model: model, projectId: projectId)
        }
        .sheet(item: $repeatTarget, onDismiss: flushA11yRestore) { target in
            RepeatSheetView(model: model, todoId: target.id)
        }
        .sheet(item: $reminderTarget, onDismiss: flushA11yRestore) { target in
            ReminderSheetView(model: model, todoId: target.id)
        }
    }

    private func noteA11yRestore(_ target: DayruleA11yFocus) {
        restoreA11yTo = target
    }

    private func noteA11yRestore(todoId: ID) {
        restoreA11yTo = .todo(todoId)
    }

    private func flushA11yRestore() {
        let target = restoreA11yTo
        restoreA11yTo = nil
        AccessibilityFocusRestore.afterDismiss {
            a11yFocus = target
        }
    }

    private func presentEditor(id: ID) {
        noteA11yRestore(todoId: id)
        editTarget = EditTarget(id: id)
    }

    private func presentWhen(ids: [ID]) {
        if let id = ids.first { noteA11yRestore(todoId: id) }
        whenTarget = WhenTarget(ids: ids)
    }

    private func presentDeadline(ids: [ID]) {
        if let id = ids.first { noteA11yRestore(todoId: id) }
        deadlineTarget = WhenTarget(ids: ids)
    }

    private func presentTags(ids: [ID]) {
        if let id = ids.first { noteA11yRestore(todoId: id) }
        tagTarget = WhenTarget(ids: ids)
    }

    private func presentMove(ids: [ID]) {
        if let id = ids.first { noteA11yRestore(todoId: id) }
        moveTarget = WhenTarget(ids: ids)
    }

    private func presentRepeat(todoId: ID) {
        noteA11yRestore(todoId: todoId)
        repeatTarget = EditTarget(id: todoId)
    }

    private func presentReminder(todoId: ID) {
        noteA11yRestore(todoId: todoId)
        reminderTarget = EditTarget(id: todoId)
    }

    private var ctx: Lists.Context {
        Lists.Context(today: When.toLocalDate(Date()), keepVisible: model.linger.keepVisible)
    }

    private func displayTitle(_ title: String?) -> String {
        let value = title ?? ""
        return value.isEmpty ? "New Project" : value
    }

    private var projectTitleBinding: Binding<String> {
        Binding(
            get: { model.entities.projects[projectId]?.title ?? "" },
            set: { newValue in
                model.store.run("Rename") { d, env in
                    Commands.updateProject(d, env, id: projectId, title: newValue, notes: nil)
                }
                model.noteEntitiesChanged()
            }
        )
    }

    /// Inline notes — same live Edit path as web `ProjectPage` textarea.
    private var projectNotesBinding: Binding<String> {
        Binding(
            get: { model.entities.projects[projectId]?.notes ?? "" },
            set: { newValue in
                model.store.run("Edit") { d, env in
                    Commands.updateProject(d, env, id: projectId, title: nil, notes: newValue)
                }
                model.noteEntitiesChanged()
            }
        )
    }

    /// Same leading mark column as a to-do checkbox.
    private var overviewLeadingSlot: CGFloat {
        max(Tokens.rowLeadingSlot, checkboxDiameter + 4)
    }

    /// To-do title column: checkbox slot plus the gap before the title.
    private var overviewTitleColumn: CGFloat {
        overviewLeadingSlot + Tokens.rowGlyphSpacing
    }

    /// Mac plain-list rows already sit about 13pt into the leading slot.
    private var overviewRowOriginAdjust: CGFloat {
        #if os(macOS)
        13
        #else
        0
        #endif
    }

    /// iPad regular rows sit 4pt further in than the overview text currently
    /// lands. Nudge notes, chip labels, and progress onto the to-do title rail
    /// without moving the calendar off the checkbox column.
    private var overviewRegularTextNudge: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .regular ? Tokens.iosRegularListSystemLeading : 0
        #else
        0
        #endif
    }

    /// iOS 18 compact to-do rows sit 4pt further in than this overview note
    /// row. Shift the whole header so the calendar, notes, and progress share
    /// the checkbox and title rails.
    private var overviewCompactRowNudge: CGFloat {
        #if os(iOS)
        horizontalSizeClass == .compact ? Tokens.iosCompactListSystemLeading : 0
        #else
        0
        #endif
    }

    /// Notes, chip labels, and progress share the to-do title rail.
    private var overviewTitleColumnPad: CGFloat {
        overviewTitleColumn - overviewRowOriginAdjust + overviewRegularTextNudge
    }

    /// Chip icons share the checkbox rail.
    private var overviewMarkColumnPad: CGFloat {
        -overviewRowOriginAdjust
    }

    /// Notes, When / Deadline, and progress as one header group under the title.
    @ViewBuilder
    private func projectOverview(
        project: Project,
        progress: Lists.Progress,
        colors: DayruleColors
    ) -> some View {
        RuledRow(style: .note) {
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                TextField(
                    "Add notes",
                    text: projectNotesBinding,
                    prompt: Text("Add notes").foregroundStyle(colors.textSecondary),
                    axis: .vertical
                )
                .font(.subheadline)
                .foregroundStyle(colors.textSecondary)
                .lineLimit(1...12)
                .textFieldStyle(.plain)
                .labelsHidden()
                .focused($notesFocused)
                .dayruleClearFieldEditor(isFocused: notesFocused)
                .padding(.vertical, 0)
                .padding(.leading, overviewTitleColumnPad)
                // Mac AppKit field editor sits a couple of points past a plain
                // `Text` — same optical nudge as the Add field.
                #if os(macOS)
                .padding(.leading, -2)
                #endif
                .accessibilityLabel("Project notes")
                .accessibilityIdentifier("project.notes")

                HStack(spacing: Tokens.Space.s) {
                    overviewChip(
                        label: whenOverviewLabel(project),
                        systemImage: "calendar",
                        isOverdue: false,
                        usesMarkSlot: true,
                        colors: colors
                    ) {
                        noteA11yRestore(.detailActions)
                        presentWhen(ids: [projectId])
                    }
                    overviewChip(
                        label: deadlineOverviewLabel(project),
                        systemImage: "flag",
                        isOverdue: Lists.isOverdue(.project(project), ctx),
                        colors: colors
                    ) {
                        noteA11yRestore(.detailActions)
                        presentDeadline(ids: [projectId])
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, overviewMarkColumnPad)

                if progress.total > 0 {
                    let countLabel = "\(progress.done) of \(progress.total) to-dos done"
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: Tokens.Space.m) {
                            Text(countLabel)
                                .dayruleMeta()
                                .monospacedDigit()
                                .foregroundStyle(colors.textSecondary)
                                .contentTransition(.numericText(value: Double(progress.done)))
                            overviewProgressBar(progress, colors: colors)
                        }
                        VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                            Text(countLabel)
                                .dayruleMeta()
                                .monospacedDigit()
                                .foregroundStyle(colors.textSecondary)
                                .contentTransition(.numericText(value: Double(progress.done)))
                            overviewProgressBar(progress, colors: colors)
                        }
                    }
                    .padding(.leading, overviewTitleColumnPad)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(countLabel)
                    .accessibilityIdentifier("project.progress")
                }
            }
            .padding(.top, Tokens.Space.xs)
            .padding(.bottom, 0)
            .padding(.leading, overviewCompactRowNudge)
        }
    }

    /// Slim paper track, same 4pt ink bar as the web project header.
    private func overviewProgressBar(_ progress: Lists.Progress, colors: DayruleColors) -> some View {
        let fraction = progress.total == 0
            ? 0
            : CGFloat(progress.done) / CGFloat(progress.total)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(colors.hairline)
                Capsule()
                    .fill(colors.accent)
                    .frame(width: max(0, geo.size.width * fraction))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    private func whenOverviewLabel(_ project: Project) -> String {
        if project.start == .later { return "Not now" }
        if let date = project.startDate {
            return "When: \(DayruleDateFormat.relative(date, today: ctx.today))"
        }
        return "When"
    }

    private func deadlineOverviewLabel(_ project: Project) -> String {
        guard let deadline = project.deadline else { return "Deadline" }
        return "Deadline: \(DayruleDateFormat.relative(deadline, today: ctx.today))"
    }

    private func overviewChip(
        label: String,
        systemImage: String,
        isOverdue: Bool,
        usesMarkSlot: Bool = false,
        colors: DayruleColors,
        action: @escaping () -> Void
    ) -> some View {
        // Layout stays on the header rhythm. Extra vertical padding
        // keeps a 44pt hit area without giving that height to the stack.
        let chipHitInset = max(0, (Tokens.minHit - 24) / 2)
        return Button(action: action) {
            HStack(spacing: usesMarkSlot ? Tokens.rowGlyphSpacing + overviewRegularTextNudge : Tokens.Space.xs) {
                Image(systemName: systemImage)
                    .imageScale(.small)
                    .frame(
                        width: usesMarkSlot ? overviewLeadingSlot : 16,
                        alignment: .center
                    )
                Text(label)
            }
            .dayruleMeta()
            .foregroundStyle(isOverdue ? colors.deadline : colors.textSecondary)
            .lineLimit(2)
            .padding(.vertical, Tokens.Space.xs)
            .padding(.trailing, Tokens.Space.s)
            .frame(minHeight: 24)
            .padding(.vertical, chipHitInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 24)
        .accessibilityLabel(label)
        .accessibilityInputLabels({
            let short = label.split(separator: ":").first.map(String.init) ?? label
            return [label, short]
        }())
    }

    // MARK: - Editor presentation (PLAN §6.5: full screen on iPhone, sheet elsewhere)

    private var editorIsFullScreen: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var sheetEditTarget: Binding<EditTarget?> {
        Binding(
            get: { editorIsFullScreen ? nil : editTarget },
            set: { editTarget = $0 }
        )
    }

    private var coverEditTarget: Binding<EditTarget?> {
        Binding(
            get: { editorIsFullScreen ? editTarget : nil },
            set: { editTarget = $0 }
        )
    }

    // MARK: - Rows

    @ViewBuilder
    private func reorderableTodoRow(
        _ todo: Todo,
        ctx: Lists.Context,
        colors: DayruleColors,
        peers: [ID]
    ) -> some View {
        #if os(iOS)
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            todoRow(todo, ctx: ctx, colors: colors, peers: peers)
                .draggable(todo.id) {
                    Text(todo.title.isEmpty ? "Untitled" : todo.title)
                        .dayruleRowTitle()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(colors.bg)
                        .overlay(Rectangle().strokeBorder(colors.hairline, lineWidth: 1))
                }
                .dropDestination(for: String.self) { items, _ in
                    guard let from = items.first else { return false }
                    return dropTodo(dragging: from, onto: todo.id, peers: peers)
                }
                .dayrulePaperListRowFill(colors: colors)
        } else {
            todoRow(todo, ctx: ctx, colors: colors, peers: peers)
                .itemProvider { NSItemProvider(object: todo.id as NSString) }
                .dayrulePaperListRowFill(colors: colors)
        }
        #else
        todoRow(todo, ctx: ctx, colors: colors, peers: peers)
            .itemProvider { NSItemProvider(object: todo.id as NSString) }
            .dayrulePaperListRowFill(colors: colors)
        #endif
        #else
        todoRow(todo, ctx: ctx, colors: colors, peers: peers)
            .draggable(todo.id) {
                Text(todo.title.isEmpty ? "Untitled" : todo.title)
                    .dayruleRowTitle()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(colors.bg)
                    .overlay(Rectangle().strokeBorder(colors.hairline, lineWidth: 1))
            }
            .dropDestination(for: String.self) { items, _ in
                guard let from = items.first else { return false }
                return dropTodo(dragging: from, onto: todo.id, peers: peers)
            }
            .dayrulePaperListRowFill(colors: colors)
        #endif
    }

    private func todoRow(
        _ todo: Todo,
        ctx: Lists.Context,
        colors: DayruleColors,
        peers: [ID]
    ) -> some View {
        let title = todo.title.isEmpty ? "Untitled" : todo.title
        var actions: [RowAction] = [
            RowAction(name: "When…") { presentWhen(ids: [todo.id]) },
            RowAction(name: "Deadline…") { presentDeadline(ids: [todo.id]) },
            RowAction(name: "Tags…") { presentTags(ids: [todo.id]) },
            RowAction(name: "Move…") { presentMove(ids: [todo.id]) },
            RowAction(name: "Repeat…") { presentRepeat(todoId: todo.id) },
            RowAction(name: "Reminder…") { presentReminder(todoId: todo.id) },
        ]
        actions += ListReorder.moveActions(id: todo.id, peers: { peersForTodo(todo.id) }) { before, after in
            applyTodoReorder(id: todo.id, before: before, after: after, acknowledge: true)
        }
        if peers.count > 1 {
            actions += [
                RowAction(name: "Send to top") { sendTodo(todo.id, to: .top, peers: peers) },
                RowAction(name: "Send to bottom") { sendTodo(todo.id, to: .bottom, peers: peers) },
            ]
        }
        actions.append(RowAction(name: "Trash") { trash(todo.id, title: title) })
        return DayruleTodoRow(
            model: rowModel(todo, title: title, ctx: ctx),
            identifier: "project.todo.\(todo.id)",
            onToggle: { toggleComplete(todo.id, title: title) },
            onOpen: { presentEditor(id: todo.id) },
            accessibilityActions: actions,
            a11yFocus: $a11yFocus,
            a11yFocusValue: a11yFocus
        )
        .equatable()
        .opacity(model.linger.fading.contains(todo.id) ? 0 : 1)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                presentWhen(ids: [todo.id])
            } label: {
                Label("When…", systemImage: "calendar")
            }
            .tint(colors.accent)
        }
        .contextMenu {
            Section {
                Button { presentEditor(id: todo.id) } label: {
                    Label("Edit", systemImage: "pencil")
                }
            }
            Section {
                Button { presentWhen(ids: [todo.id]) } label: {
                    Label("When…", systemImage: "calendar")
                }
                Button { presentDeadline(ids: [todo.id]) } label: {
                    Label("Deadline…", systemImage: "flag")
                }
                Button { presentTags(ids: [todo.id]) } label: {
                    Label("Tags…", systemImage: "tag")
                }
                Button { presentMove(ids: [todo.id]) } label: {
                    Label("Move…", systemImage: "arrow.right.square")
                }
                Button { presentRepeat(todoId: todo.id) } label: {
                    Label("Repeat…", systemImage: "repeat")
                }
                Button { presentReminder(todoId: todo.id) } label: {
                    Label("Reminder…", systemImage: "bell")
                }
            }
            if peers.count > 1 {
                Section {
                    Button { sendTodo(todo.id, to: .top, peers: peers) } label: {
                        Label("Send to top", systemImage: "arrow.up.to.line")
                    }
                    .disabled(peers.first == todo.id)
                    .accessibilityIdentifier("todo.sendToTop")
                    Button { sendTodo(todo.id, to: .bottom, peers: peers) } label: {
                        Label("Send to bottom", systemImage: "arrow.down.to.line")
                    }
                    .disabled(peers.last == todo.id)
                    .accessibilityIdentifier("todo.sendToBottom")
                }
            }
            Section {
                if todo.status == .open {
                    Button { toggleComplete(todo.id, title: title) } label: {
                        Label("Complete", systemImage: "checkmark.circle")
                    }
                    Button { cancel(todo.id, title: title) } label: {
                        Label("Cancel", systemImage: "xmark.circle")
                    }
                } else {
                    Button { toggleComplete(todo.id, title: title) } label: {
                        Label("Reopen", systemImage: "arrow.uturn.backward.circle")
                    }
                }
                Button { convertTodoToProject(todo.id, title: title) } label: {
                    Label("Convert to Project", systemImage: "bookmark")
                }
            }
            Button(role: .destructive) { trash(todo.id, title: title) } label: {
                Label("Trash", systemImage: "trash")
            }
        }
        .dayrulePaperListRowFill(colors: colors)
    }

    private func convertTodoToProject(_ id: ID, title: String) {
        do {
            let project = try model.store.run("Convert to Project") { d, env in
                try Commands.convertTodoToProject(d, env, todoId: id)
            }
            model.noteEntitiesChanged()
            model.undoNotice("Converted \(title) to a project")
            onOpenProject?(project.id)
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    private func rowModel(_ todo: Todo, title: String, ctx: Lists.Context) -> TodoRowModel {
        let checklist = model.entities.checklistItems.values.filter { $0.todoId == todo.id }
        return TodoRowModel(
            id: todo.id,
            title: title,
            status: todo.status,
            subtitle: todo.deadline.map { DayruleDateFormat.due($0, today: ctx.today) },
            subtitleIsOverdue: Lists.isOverdue(.todo(todo), ctx),
            hasReminder: todo.reminderAt != nil,
            repeats: todo.repeat != nil || todo.repeatTemplateId != nil,
            hasNotes: !todo.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            checklist: checklist.isEmpty
                ? nil
                : (done: checklist.filter(\.done).count, total: checklist.count)
        )
    }

    @ViewBuilder
    private func addRow(headingId: ID?, draft: Binding<String>) -> some View {
        PaperAddRow(
            title: draft,
            canAdd: !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            fieldIdentifier: headingId.map { "project.addField.\($0)" } ?? "project.addField",
            buttonIdentifier: headingId.map { "project.addButton.\($0)" } ?? "project.addButton"
        ) {
            addTodo(headingId: headingId, draft: draft)
        }
    }

    // MARK: - Reorder

    private static let looseReorderCollection = "loose"

    #if os(iOS)
    private struct IOSProjectReorderAvailability: ViewModifier {
        var enabled: Bool
        var move: (_ sources: [ID], _ collection: String, _ before: ID?, _ atEnd: Bool) -> Void

        func body(content: Content) -> some View {
            #if compiler(>=6.4)
            if #available(iOS 27.0, *) {
                content.reorderContainer(for: Todo.self, itemID: \.id, in: String.self, isEnabled: enabled) { difference in
                    switch difference.destination.position {
                    case .before(let onto):
                        move(difference.sources, difference.destination.collectionID, onto, false)
                    case .end:
                        move(difference.sources, difference.destination.collectionID, nil, true)
                    }
                }
            } else {
                content
            }
            #else
            content
            #endif
        }
    }

    private func applyProjectReorder(
        sources: [ID],
        collection: String,
        before onto: ID?,
        atEnd: Bool
    ) {
        guard let id = sources.first else { return }
        let peers = peersForTodo(id)
        let destinationPeers: [ID]
        if collection == Self.looseReorderCollection {
            destinationPeers = Lists.projectView(model.entities, projectId, ctx)?.todos.map(\.id) ?? []
        } else {
            destinationPeers = Lists.projectView(model.entities, projectId, ctx)?
                .headings.first(where: { $0.heading.id == collection })?
                .todos.map(\.id) ?? []
        }
        guard peers.contains(id), destinationPeers.contains(id) else { return }
        guard let neighbours = ListReorder.neighbours(
            peers: peers,
            dragging: id,
            before: onto,
            atEnd: atEnd
        ) else { return }
        applyTodoReorder(id: id, before: neighbours.before, after: neighbours.after)
    }
    #endif

    private func peersForTodo(_ id: ID) -> [ID] {
        guard let view = Lists.projectView(model.entities, projectId, ctx) else { return [] }
        if view.todos.contains(where: { $0.id == id }) {
            return view.todos.map(\.id)
        }
        for group in view.headings where group.todos.contains(where: { $0.id == id }) {
            return group.todos.map(\.id)
        }
        return []
    }

    private func sendTodo(_ id: ID, to edge: ListReorder.ListEdge, peers: [ID]) {
        guard let neighbours = ListReorder.neighbours(peers: peers, id: id, to: edge)
        else { return }
        applyTodoReorder(id: id, before: neighbours.before, after: neighbours.after, acknowledge: true)
    }

    private func moveTodos(peers: [ID], source: IndexSet, destination: Int) {
        guard let neighbours = ListReorder.neighbours(
            peers: peers,
            source: source,
            destination: destination
        ) else { return }
        applyTodoReorder(id: neighbours.id, before: neighbours.before, after: neighbours.after)
    }

    @discardableResult
    private func dropTodo(dragging: ID, onto: ID, peers: [ID]) -> Bool {
        guard let neighbours = ListReorder.neighbours(peers: peers, dragging: dragging, onto: onto)
        else { return false }
        applyTodoReorder(id: dragging, before: neighbours.before, after: neighbours.after)
        return true
    }

    private func applyTodoReorder(id: ID, before: ID?, after: ID?, acknowledge: Bool = false) {
        let snapshot = model.entities
        do {
            try model.store.run("Reorder") { d, env in
                try Commands.reorder(
                    d,
                    env,
                    collection: .todos,
                    id: id,
                    field: .order,
                    before: before,
                    after: after
                )
            }
            guard model.entities != snapshot else { return }
            model.noteEntitiesChanged()
            if acknowledge {
                model.feedbackReorder()
            }
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    // MARK: - Actions

    private func addTodo(headingId: ID?, draft: Binding<String>, when chip: AddWhenChoice? = nil) {
        let title = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        do {
            _ = try model.store.run("Add") { d, env in
                let captured = try Commands.createTodoFromCapture(
                    d, env,
                    rawTitle: title,
                    placement: .project(projectId: projectId, headingId: headingId)
                )
                if let chip, !captured.appliedWhen {
                    try Commands.setWhen(
                        d, env,
                        ids: [captured.todo.id],
                        when: chip.commandsWhen(today: env.today)
                    )
                }
                return captured.todo
            }
            draft.wrappedValue = ""
            model.noteEntitiesChanged()
            model.feedbackAdd()
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    private func addHeading() {
        do {
            let heading = try model.store.run("New Heading") { d, env in
                try Commands.createHeading(d, env, projectId: projectId, title: "New Heading")
            }
            model.noteEntitiesChanged()
            // Straight into rename, so "New Heading" never lingers as a placeholder.
            noteA11yRestore(.detailActions)
            headingTarget = EditTarget(id: heading.id)
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    private func toggleComplete(_ id: ID, title: String) {
        let open = model.entities.todos[id]?.status == .open
        let status: Status = open ? .completed : .open
        let before = model.entities
        model.store.run(status == .completed ? "Complete" : "Reopen") { d, env in
            Commands.setStatus(d, env, ids: [id], status: status)
        }
        guard model.entities != before else { return }
        if status == .completed {
            // Keep the row for the pop and tick; the notice also announces it (PLAN §6.7).
            model.linger.hold(id)
            model.noteEntitiesChanged()
            model.feedbackCompleted(list: nil, openBefore: 0)
            model.undoNotice("Completed \(title)")
        } else {
            model.linger.release(id)
            model.noteEntitiesChanged()
            model.feedbackReopen()
        }
    }

    private func cancel(_ id: ID, title: String) {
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

    private func trashProject(title: String) {
        let before = model.entities
        model.store.run("Trash Project") { d, env in
            Commands.trashItems(d, env, ids: [projectId])
        }
        guard model.entities != before else { return }
        model.noteEntitiesChanged()
        model.feedbackTrash()
        model.undoNotice("Moved \(title) to Trash")
        dismiss()
    }

    private func toggleProjectComplete(title: String) {
        let open = model.entities.projects[projectId]?.status == .open
        let status: Status = open ? .completed : .open
        let before = model.entities
        model.store.run(status == .completed ? "Complete Project" : "Reopen Project") { d, env in
            Commands.setStatus(d, env, ids: [projectId], status: status)
        }
        guard model.entities != before else { return }
        model.noteEntitiesChanged()
        if status == .completed {
            model.feedbackCompleted(list: nil, openBefore: 0, source: "completeProject")
            model.undoNotice("Completed \(title)")
        } else {
            model.feedbackReopen()
        }
    }

    private func parkProject(title: String) {
        do {
            try model.store.run("Not now") { d, env in
                try Commands.setWhen(d, env, ids: [projectId], when: .later)
            }
            model.noteEntitiesChanged()
            model.undoNotice("Moved \(title) to Not now")
        } catch {
            model.notices.post(Notice(kind: .error, message: error.localizedDescription))
        }
    }

    private func convertToTodo(title: String) {
        do {
            _ = try model.store.run("Convert to To-Do") { d, env in
                try Commands.convertProjectToTodo(d, env, projectId: projectId)
            }
            model.noteEntitiesChanged()
            model.undoNotice("Converted \(title) to a to-do")
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    private func convertHeadingToProject(_ id: ID, title: String) {
        do {
            let project = try model.store.run("Convert Heading to Project") { d, env in
                try Commands.convertHeadingToProject(d, env, headingId: id)
            }
            model.noteEntitiesChanged()
            model.undoNotice("Converted \(title) to a project")
            onOpenProject?(project.id)
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }
}
