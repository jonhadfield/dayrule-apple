import SwiftUI

/// Area page: nested projects and loose to-dos (web `AreaPage`, M5).
struct AreaDetailView: View {
    @Bindable var model: AppModel
    let areaId: ID
    var onOpenProject: (ID) -> Void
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
    @State private var whenTarget: WhenTarget?
    @State private var deadlineTarget: WhenTarget?
    @State private var tagTarget: WhenTarget?
    @State private var moveTarget: WhenTarget?
    @State private var repeatTarget: EditTarget?
    @State private var reminderTarget: EditTarget?
    @FocusState private var titleFocused: Bool
    @State private var detailWidth: CGFloat = 0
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
        let view = Lists.areaView(model.entities, areaId, ctx)
        let title = displayTitle(view?.area.title)
        List {
            if let view {
                ForEach(view.projects, id: \.id) { project in
                    RuledRow {
                        Button {
                            onOpenProject(project.id)
                        } label: {
                            HStack(spacing: Tokens.rowGlyphSpacing) {
                                Image(systemName: "bookmark")
                                    .foregroundStyle(colors.textSecondary)
                                    .frame(width: Tokens.rowLeadingSlot)
                                    .accessibilityHidden(true)
                                Text(project.title.isEmpty ? "New Project" : project.title)
                                    .dayruleRowTitle()
                                    .foregroundStyle(colors.text)
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .accessibilityIdentifier("area.project.\(project.id)")
                }

                if !view.todos.isEmpty, !view.projects.isEmpty {
                    Section {
                        ForEach(view.todos, id: \.id) { todo in
                            todoRow(todo, ctx: ctx, colors: colors)
                        }
                    } header: {
                        DayruleSectionHeader(title: "To-Dos", tone: .muted, style: .caps)
                    }
                } else {
                    ForEach(view.todos, id: \.id) { todo in
                        todoRow(todo, ctx: ctx, colors: colors)
                    }
                }
            } else {
                DayruleEmptyState(systemImage: "shippingbox", accessibilityLabel: "Area not found")
            }
        }
        .listStyle(.plain)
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
                        title: orgDrafts.areaTitleBinding(for: areaId),
                        colors: colors,
                        fieldIdentifier: "area.addField",
                        buttonIdentifier: "area.addButton",
                        onSubmit: { _, when in
                            addTodo(draft: orgDrafts.areaTitleBinding(for: areaId), when: when)
                        },
                        onWhenChipChange: { model.feedbackSelection(source: "addChip") }
                    )
                }
            }
        }
        .dayruleEditablePageTitle(
            text: areaTitleBinding,
            prompt: "New Area",
            accessibilityLabel: "Area title",
            identifier: "area.title",
            focused: $titleFocused
        )
        .environment(\.dayruleReadingMargin, readingMargin)
        #if os(macOS)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(colors.bg)
        #endif
        .onAppear {
            if (view?.area.title ?? "").isEmpty {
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
                Button {
                    addProject()
                } label: {
                    Label("New Project", systemImage: "bookmark")
                }
                .help("New Project")
                .accessibilityIdentifier("area.newProject")
            }
            .dayruleHideToolbarGlass()
            ToolbarItem(placement: .primaryAction) {
                Button(role: .destructive) {
                    trashArea(title: title)
                } label: {
                    Label("Trash", systemImage: "trash")
                }
                .help("Move area to Trash")
                .accessibilityIdentifier("area.trash")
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
        return value.isEmpty ? "New Area" : value
    }

    private var areaTitleBinding: Binding<String> {
        Binding(
            get: { model.entities.areas[areaId]?.title ?? "" },
            set: { newValue in
                model.store.run("Rename Area") { d, env in
                    Commands.renameArea(d, env, id: areaId, title: newValue)
                }
                model.noteEntitiesChanged()
            }
        )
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
    private func todoRow(_ todo: Todo, ctx: Lists.Context, colors: DayruleColors) -> some View {
        let title = todo.title.isEmpty ? "Untitled" : todo.title
        DayruleTodoRow(
            model: rowModel(todo, title: title, ctx: ctx),
            identifier: "area.todo.\(todo.id)",
            onToggle: { toggleComplete(todo.id, title: title) },
            onOpen: { presentEditor(id: todo.id) },
            accessibilityActions: [
                RowAction(name: "When…") { presentWhen(ids: [todo.id]) },
                RowAction(name: "Deadline…") { presentDeadline(ids: [todo.id]) },
                RowAction(name: "Tags…") { presentTags(ids: [todo.id]) },
                RowAction(name: "Move…") { presentMove(ids: [todo.id]) },
                RowAction(name: "Repeat…") { presentRepeat(todoId: todo.id) },
                RowAction(name: "Reminder…") { presentReminder(todoId: todo.id) },
                RowAction(name: "Trash") { trash(todo.id, title: title) },
            ],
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
            onOpenProject(project.id)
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

    // MARK: - Actions

    private func addTodo(draft: Binding<String>, when chip: AddWhenChoice? = nil) {
        let title = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        do {
            _ = try model.store.run("Add") { d, env in
                let captured = try Commands.createTodoFromCapture(
                    d, env,
                    rawTitle: title,
                    placement: .area(areaId: areaId)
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

    private func addProject() {
        do {
            let project = try model.store.run("New Project") { d, env in
                try Commands.createProject(d, env, title: "", areaId: areaId)
            }
            model.noteEntitiesChanged()
            onOpenProject(project.id)
        } catch {
            model.postUserError(error.localizedDescription)
        }
    }

    private func trashArea(title: String) {
        let before = model.entities
        model.store.run("Trash Area") { d, env in
            Commands.trashItems(d, env, ids: [areaId])
        }
        guard model.entities != before else { return }
        model.noteEntitiesChanged()
        model.feedbackTrash()
        model.undoNotice("Moved \(title) to Trash")
        dismiss()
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
}
