import SwiftUI

/// Deadline picker: free-text parse (same as When) + calendar + clear (M5).
struct DeadlineSheetView: View {
    @Bindable var model: AppModel
    let ids: [ID]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var freeText = ""
    @State private var parseError: String?
    @State private var pickedDate = Date()
    @State private var didSeedCalendar = false
    @State private var calendarChosen = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        DayruleSheet(
            title: "Deadline",
            confirm: SheetAction(
                title: "Save",
                identifier: "deadline.useCalendar",
                isEnabled: saveEnabled
            ) {
                commitSave()
            },
            size: .tall
        ) {
            List {
                if let label = currentLabel {
                    Section {
                        Text(label)
                            .foregroundStyle(colors.textSecondary)
                            .accessibilityIdentifier(isMixed ? "deadline.mixed" : "deadline.current")
                            .dayruleSheetRow(colors: colors)
                    }
                }
                Section {
                    HStack(spacing: Tokens.Space.s) {
                        TextField(
                            "Type a date",
                            text: $freeText,
                            prompt: Text("Fri, tomorrow, 15 Oct…")
                                .foregroundStyle(colors.textSecondary)
                        )
                        .dayruleBareField(colors: colors)
                        .focused($fieldFocused)
                        .submitLabel(.done)
                        .accessibilityIdentifier("deadline.field")
                        .onSubmit(commitSave)
                        Button("Apply", action: commitSave)
                            .buttonStyle(.borderless)
                            .disabled(trimmedText.isEmpty)
                    }
                    .dayruleSheetRow(colors: colors)
                    if let parseError {
                        Text(parseError)
                            .font(DayruleType.error)
                            .foregroundStyle(colors.deadline)
                            .transition(.dayruleInlineError)
                            .dayruleSheetRow(colors: colors)
                    }
                } header: {
                    DayruleSectionHeader(title: "Type a date", surface: .sheet)
                }
                Section {
                    DatePicker(
                        "Deadline",
                        selection: $pickedDate,
                        displayedComponents: .date
                    )
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .dayruleSheetRow(colors: colors)
                } header: {
                    DayruleSectionHeader(title: "Calendar", surface: .sheet)
                }
                SheetClearSection(
                    title: "Remove deadline",
                    isVisible: DateSheetState.anyHasDeadline(ids: ids, in: model.entities),
                    identifier: "deadline.clear"
                ) {
                    apply(nil)
                }
            }
            .listStyle(.plain)
            .dayruleAnimation(Motion.quick, value: parseError)
            .onChange(of: freeText) {
                parseError = nil
                model.resolveValidationError(source: "deadline")
            }
            .onChange(of: pickedDate) { _, newDate in
                guard didSeedCalendar else { return }
                calendarChosen = true
                if !trimmedText.isEmpty {
                    freeText = When.toLocalDate(newDate)
                    parseError = nil
                    model.resolveValidationError(source: "deadline")
                }
            }
            .onAppear(perform: seedCalendar)
            .onDisappear {
                model.resolveValidationError(source: "deadline")
            }
        }
    }

    private var trimmedText: String {
        freeText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var currentDeadlines: [LocalDate?] {
        DateSheetState.deadlines(ids: ids, in: model.entities)
    }

    private var selection: SharedSelection<LocalDate> {
        SharedSelection.reduce(currentDeadlines)
    }

    private var isMixed: Bool {
        if case .mixed = selection { return true }
        return false
    }

    private var currentLabel: String? {
        switch selection {
        case .none:
            return nil
        case .common(let date):
            return DayruleDateFormat.due(date, today: When.toLocalDate(Date()))
        case .mixed(let count):
            return DateSheetState.mixedLabel(count: count)
        }
    }

    private var saveEnabled: Bool {
        if isMixed { return !trimmedText.isEmpty || calendarChosen }
        return true
    }

    private func seedCalendar() {
        if case .common(let current) = selection, let date = When.fromLocalDate(current) {
            pickedDate = date
        }
        didSeedCalendar = true
    }

    private func commitSave() {
        switch DateSheetState.deadlineCommit(
            typed: freeText,
            pickerDate: When.toLocalDate(pickedDate),
            current: currentDeadlines,
            calendarChosen: calendarChosen
        ) {
        case .invalid(let message):
            showParseError(message)
        case .needsChoice:
            return
        case .unchanged:
            dismiss()
        case .write(let deadline):
            apply(deadline)
        }
    }

    private func apply(_ deadline: LocalDate?) {
        if DateSheetState.deadlineAlreadyApplied(current: currentDeadlines, proposed: deadline) {
            dismiss()
            return
        }
        model.store.run("Deadline") { d, env in
            Commands.setDeadline(d, env, ids: ids, deadline: deadline)
        }
        model.noteEntitiesChanged()
        model.feedbackSelection(source: "deadline")
        model.undoNotice(undoMessage(for: deadline))
        dismiss()
    }

    private func undoMessage(for deadline: LocalDate?) -> String {
        guard let deadline else { return "Removed deadline" }
        return "Deadline \(DayruleDateFormat.relative(deadline, today: When.toLocalDate(Date())))"
    }

    private func showParseError(_ message: String) {
        parseError = message
        fieldFocused = true
        AccessibilityNotification.Announcement(message).post()
        model.feedbackFailed(message, source: "deadline")
    }
}
