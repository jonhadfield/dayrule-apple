import SwiftUI

#if os(iOS)

/// Pick Apple calendars to show as a read-only overlay on Today and Scheduled.
struct AppleCalendarImportSheet: View {
    @Bindable var model: AppModel
    var onFinished: (Result<Int, Error>) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var calendars: [AppleCalendarImporter.CalendarInfo] = []
    @State private var selected: Set<String> = []
    @State private var busy = false
    @State private var loadError: String?

    var body: some View {
        let colors = DayruleColors.resolve(
            colorScheme: colorScheme,
            contrast: colorSchemeContrast,
            reduceTransparency: reduceTransparency
        )
        DayruleSheet(
            title: "Apple Calendar",
            dismissTitle: "Cancel",
            dismissPlacement: .cancellationAction,
            size: .tall
        ) {
            List {
                DayruleFormSection {
                    if let loadError {
                        Text(loadError)
                            .font(DayruleType.error)
                            .foregroundStyle(colors.deadline)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if calendars.isEmpty {
                        Text("No calendars on this device.")
                            .foregroundStyle(colors.textSecondary)
                    } else {
                        ForEach(calendars) { cal in
                            Toggle(isOn: binding(for: cal.id)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cal.title).foregroundStyle(colors.text)
                                    Text(cal.source)
                                        .font(DayruleType.helper)
                                        .foregroundStyle(colors.textSecondary)
                                }
                            }
                            .accessibilityIdentifier("settings.calendar.\(cal.id)")
                        }
                    }
                } header: {
                    DayruleSectionHeader(title: "Calendars", surface: .sheet)
                } footer: {
                    Text("Events appear on Today and Scheduled. They stay on this device and are not synced or written into your vault.")
                        .font(DayruleType.helper)
                        .foregroundStyle(colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .dayruleSheetRow(colors: colors)
            }
            .listStyle(.plain)
            .dayrulePaperList(macScrollFill: colors.bg)
            .tint(colors.accent)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    Task { await importSelected() }
                } label: {
                    if busy {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("Show on Today & Scheduled")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.dayrulePrimary)
                .disabled(busy || selected.isEmpty)
                .padding(Tokens.Space.l)
                .accessibilityIdentifier("settings.calendar.importConfirm")
            }
        }
        .task { await bootstrap() }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(
            get: { selected.contains(id) },
            set: { on in
                if on { selected.insert(id) } else { selected.remove(id) }
            }
        )
    }

    private func bootstrap() async {
        busy = true
        defer { busy = false }
        do {
            let ok = try await AppleCalendarImporter.requestAccess()
            guard ok else {
                loadError = AppleCalendarImporter.ImportError.accessDenied.errorDescription
                return
            }
            calendars = AppleCalendarImporter.listCalendars()
            let remembered = Set(model.calendarOverlay.calendarIdentifiers)
            if !remembered.isEmpty {
                selected = remembered.intersection(Set(calendars.map(\.id)))
            } else {
                selected = Set(calendars.map(\.id))
            }
            if calendars.isEmpty {
                loadError = AppleCalendarImporter.ImportError.noCalendars.errorDescription
            }
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func importSelected() async {
        guard !selected.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let ids = Array(selected).sorted()
            let result = try AppleCalendarImporter.fetchEvents(calendarIdentifiers: ids)
            model.calendarOverlay.apply(
                events: result.events,
                calendarIdentifiers: ids,
                sourceName: result.sourceName
            )
            onFinished(.success(result.events.count))
            dismiss()
        } catch {
            onFinished(.failure(error))
            dismiss()
        }
    }
}

#endif
