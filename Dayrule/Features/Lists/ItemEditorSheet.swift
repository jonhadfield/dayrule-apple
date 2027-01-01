import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Title/notes editor for a to-do or project (M5). Paper card with a terracotta
/// leading rule, matching web `TodoEditor` (PLAN §6.3). To-dos also edit checklist
/// items live (web `addChecklistItem` / `updateChecklistItem` / `removeChecklistItem`).
struct ItemEditorSheet: View {
    @Bindable var model: AppModel
    let id: ID
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var loadedTitle: String = ""
    @State private var loadedNotes: String = ""
    @State private var isTodo = true
    @State private var checklistError: String?
    @State private var removedChecklistUndo: ChecklistItem?
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case title, notes
        case checklist(ID)
    }

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        DayruleSheet(
            title: isTodo ? "To-do" : "Project",
            confirm: SheetAction(
                title: "Save",
                identifier: "editor.save",
                isEnabled: !trimmedTitle.isEmpty
            ) { save() },
            size: .tall,
            isDirty: title != loadedTitle || notes != loadedNotes,
            discardTitle: isTodo ? "Discard title and notes changes?" : "Discard changes?",
            discardMessage: isTodo ? "Checklist edits are already saved." : nil
        ) {
            ScrollView {
                editorCard(colors: colors)
                    .padding(Tokens.Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .task {
                load()
                #if DEBUG
                // Store-shot capture needs the editor without a focused title
                // field or software keyboard covering the checklist.
                if ProcessInfo.processInfo.environment["DAYRULE_ASC_CAPTURE"] == "1" {
                    focus = nil
                    #if os(macOS)
                    // AppKit still selects the first field when the sheet keys.
                    await clearMacCaptureTitleSelection()
                    #endif
                } else {
                    focus = .title
                }
                #else
                focus = .title
                #endif
            }
        }
    }

    private func editorCard(colors: DayruleColors) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            TextField(
                "Title",
                text: $title,
                prompt: Text("Title").foregroundStyle(colors.textSecondary),
                axis: .vertical
            )
            .dayruleRowTitle(.medium)
            .lineLimit(1...4)
            .dayruleBareField(colors: colors)
            .focused($focus, equals: .title)
            .submitLabel(.next)
            .onSubmit { focus = .notes }
            .accessibilityIdentifier("editor.title")
            .onChange(of: title) { _, value in
                // A vertical field takes Return as a newline; titles are one line,
                // so treat it as "next field".
                guard value != loadedTitle, value.contains(where: \.isNewline) else {
                    return
                }
                title = value.filter { !$0.isNewline }
                focus = .notes
            }

            TextEditor(text: $notes)
                .dayruleRowTitle()
                .frame(minHeight: notesMinHeight)
                .scrollContentBackground(.hidden)
                .foregroundStyle(colors.text)
                .focused($focus, equals: .notes)
                .overlay(alignment: .topLeading) {
                    // Hide while focused so Enter-from-title doesn’t leave a
                    // caret sitting on the word “Notes”.
                    if notes.isEmpty, focus != .notes {
                        Text("Notes")
                            .dayruleRowTitle()
                            .foregroundStyle(colors.textSecondary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Notes")
                .accessibilityIdentifier("editor.notes")

            if isTodo {
                checklistSection(colors: colors)
            }
        }
        .padding(Tokens.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.sidebarWash)
        .clipShape(RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous)
                .strokeBorder(colors.hairline, lineWidth: 1)
        )
        // Terracotta leading rule (web `border-l-[3px] border-l-accent`).
        .overlay(alignment: .leading) {
            colors.accent
                .frame(width: 3)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: Tokens.radiusCard,
                        bottomLeadingRadius: Tokens.radiusCard,
                        style: .continuous
                    )
                )
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func checklistSection(colors: DayruleColors) -> some View {
        let items = checklistItems
        VStack(alignment: .leading, spacing: 0) {
            Text("Checklist changes save immediately")
                .font(DayruleType.helper)
                .foregroundStyle(colors.textSecondary)
                .padding(.top, Tokens.Space.xs)
                .accessibilityIdentifier("editor.checklist.saveHint")
            if !items.isEmpty {
                colors.hairline.frame(height: 1)
                    .padding(.top, Tokens.Space.xs)
                ForEach(items, id: \.id) { item in
                    checklistRow(item, colors: colors)
                    colors.hairline.frame(height: 1)
                }
            }
            Button {
                addChecklistItem()
            } label: {
                Label("Add checklist item", systemImage: "plus")
                    .font(DayruleType.meta)
                    .foregroundStyle(colors.textSecondary)
                    .frame(minHeight: Tokens.minHit, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, Tokens.Space.s)
            .accessibilityIdentifier("editor.checklist.add")
            .accessibilityLabel("Add checklist item")

            if let checklistError {
                Text(checklistError)
                    .font(DayruleType.error)
                    .foregroundStyle(colors.deadline)
                    .padding(.top, Tokens.Space.xs)
                    .accessibilityIdentifier("editor.checklist.error")
            }
            if removedChecklistUndo != nil {
                Button("Undo remove") {
                    restoreRemovedChecklist()
                }
                .buttonStyle(.dayruleLink)
                .padding(.top, Tokens.Space.xs)
                .accessibilityIdentifier("editor.checklist.undoRemove")
            }
        }
    }

    private func checklistRow(_ item: ChecklistItem, colors: DayruleColors) -> some View {
        HStack(spacing: Tokens.Space.s) {
            Button {
                toggleChecklistDone(item)
            } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(item.done ? colors.accent : colors.textSecondary)
                    .imageScale(.medium)
                    .frame(width: Tokens.minHit, height: Tokens.minHit)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(checklistDoneLabel(item))
            .accessibilityIdentifier("editor.checklist.done.\(item.id)")

            TextField(
                "Checklist item",
                text: Binding(
                    get: { model.entities.checklistItems[item.id]?.title ?? item.title },
                    set: { setChecklistTitle(item.id, $0) }
                ),
                prompt: Text("Item").foregroundStyle(colors.textSecondary)
            )
            .font(DayruleType.meta)
            .strikethrough(item.done)
            .foregroundStyle(item.done ? colors.textSecondary : colors.text)
            .dayruleBareField(colors: colors)
            .focused($focus, equals: .checklist(item.id))
            .submitLabel(.next)
            .onSubmit { addChecklistItem() }
            .accessibilityIdentifier("editor.checklist.title.\(item.id)")

            Button {
                removeChecklistItem(item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: Tokens.minHit, height: Tokens.minHit)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(checklistRemoveLabel(item))
            .accessibilityIdentifier("editor.checklist.remove.\(item.id)")
        }
        .padding(.vertical, Tokens.Space.xs)
    }

    private var checklistItems: [ChecklistItem] {
        model.entities.checklistItems.values
            .filter { $0.todoId == id }
            .sorted { Order.compareKeys($0.order, $1.order) < 0 }
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Empty, unfocused notes shrink when a checklist is present so the items
    /// sit closer to the title. Focus or existing notes restore the taller field.
    private var notesMinHeight: CGFloat {
        let collapsed = isTodo
            && !checklistItems.isEmpty
            && notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && focus != .notes
        return collapsed ? 52 : 120
    }

    private func checklistItemName(_ item: ChecklistItem) -> String {
        let title = (model.entities.checklistItems[item.id]?.title ?? item.title)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "checklist item" : title
    }

    private func checklistDoneLabel(_ item: ChecklistItem) -> String {
        let name = checklistItemName(item)
        return item.done ? "Mark \(name) not done" : "Mark \(name) done"
    }

    private func checklistRemoveLabel(_ item: ChecklistItem) -> String {
        "Remove \(checklistItemName(item))"
    }

    private func load() {
        if let t = model.entities.todos[id] {
            isTodo = true
            title = t.title
            notes = t.notes
        } else if let p = model.entities.projects[id] {
            isTodo = false
            title = p.title
            notes = p.notes
        }
        loadedTitle = title
        loadedNotes = notes
    }

    private func save() {
        let trimmed = trimmedTitle
        guard !trimmed.isEmpty else { return }
        model.store.run("Edit") { d, env in
            if isTodo {
                Commands.updateTodo(d, env, id: id, title: trimmed, notes: notes)
            } else {
                Commands.updateProject(d, env, id: id, title: trimmed, notes: notes)
            }
        }
        model.noteEntitiesChanged()
        dismiss()
    }

    private func addChecklistItem() {
        do {
            let item = try model.store.run("Checklist") { d, env in
                try Commands.addChecklistItem(d, env, todoId: id, title: "")
            }
            model.noteEntitiesChanged()
            checklistError = nil
            focus = .checklist(item.id)
        } catch {
            showChecklistError(error.localizedDescription)
        }
    }

    private func toggleChecklistDone(_ item: ChecklistItem) {
        guard let current = model.entities.checklistItems[item.id] else { return }
        let wasDone = current.done
        model.store.run("Checklist") { d, env in
            Commands.updateChecklistItem(d, env, id: item.id, done: !wasDone)
        }
        model.noteEntitiesChanged()
        if ChecklistFeedback.shouldPulse(
            before: wasDone,
            after: model.entities.checklistItems[item.id]?.done
        ) {
            model.feedbackSelection(source: "checklist")
        }
    }

    private func setChecklistTitle(_ itemId: ID, _ title: String) {
        model.store.run("Checklist") { d, env in
            Commands.updateChecklistItem(d, env, id: itemId, title: title)
        }
        model.noteEntitiesChanged(animation: nil)
    }

    private func removeChecklistItem(_ itemId: ID) {
        guard let item = model.entities.checklistItems[itemId] else { return }
        let remaining = checklistItems.filter { $0.id != itemId }
        let next = remaining.first { Order.compareKeys($0.order, item.order) > 0 } ?? remaining.last
        model.store.run("Checklist") { d, _ in
            Commands.removeChecklistItem(d, id: itemId)
        }
        model.noteEntitiesChanged()
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        removedChecklistUndo = title.isEmpty ? nil : item
        if let next {
            focus = .checklist(next.id)
        } else {
            focus = nil
        }
    }

    private func restoreRemovedChecklist() {
        guard let item = removedChecklistUndo else { return }
        model.store.run("Restore checklist") { d, env in
            var restored = item
            restored.updatedAt = ISOStamp.format(env.now)
            d.putChecklistItem(restored)
        }
        model.noteEntitiesChanged()
        removedChecklistUndo = nil
        focus = .checklist(item.id)
    }

    private func showChecklistError(_ message: String) {
        checklistError = message
        AccessibilityNotification.Announcement(message).post()
        model.feedbackFailed(message, source: "checklist")
    }

    #if DEBUG && os(macOS)
    /// Drop AppKit's select-all on the title field so store shots show the
    /// heading as plain text, matching the iPhone and iPad editor captures.
    private func clearMacCaptureTitleSelection() async {
        for _ in 0..<5 {
            await Task.yield()
            if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
                    let end = (editor.string as NSString).length
                    editor.setSelectedRange(NSRange(location: end, length: 0))
                }
                window.makeFirstResponder(nil)
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
        focus = nil
    }
    #endif
}
