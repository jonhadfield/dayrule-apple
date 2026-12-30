import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// Device Settings: sync (M4), Done mode + data export/import + Help (M5).
struct SettingsView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var importError: String?
    @State private var importSummary: String?
    @State private var showImporter = false
    #if os(iOS)
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var showCalendarImporter = false
    @State private var calendarSummary: String?
    @State private var calendarError: String?
    #endif
    @State private var remindersOn = DeviceReminderPrefs.enabled
    @State private var showReminderTitles = DeviceReminderPrefs.showTitles
    @State private var reminderError: String?
    @State private var unlockBusy: UnlockMethod?
    @State private var unlockError: UnlockError?
    @State private var confirmingSignOut = false
    @State private var signOutHasPending = false
    /// Local so the picker/footer update without waiting on a browser-wide
    /// `entitiesEpoch` bump (held while Settings is open — decision 59).
    @State private var doneMode: DoneMode = .immediately
    @AppStorage("dayrule.appearance") private var appearanceRaw = AppearancePreference.system.rawValue
    @AppStorage(DeviceFeedbackPrefs.soundsKey) private var soundsEnabled = true
    @AppStorage(DeviceFeedbackPrefs.hapticsKey) private var hapticsEnabled = true
    #if os(iOS)
    @AppStorage(DeviceTextSizePrefs.key) private var textSizeRaw = TextSizePreference.default.rawValue
    #endif

    private enum UnlockMethod: Equatable {
        case biometric, passkey
    }

    private struct UnlockError: Equatable {
        var method: UnlockMethod
        var message: String
    }

    private var appearanceBinding: Binding<AppearancePreference> {
        Binding(
            get: { AppearancePreference(rawValue: appearanceRaw) ?? .system },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    #if os(iOS)
    private var textSizeBinding: Binding<TextSizePreference> {
        Binding(
            get: { TextSizePreference(rawValue: textSizeRaw) ?? .default },
            set: { textSizeRaw = $0.rawValue }
        )
    }
    #endif

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        DayruleSheet(
            title: "Settings",
            dismissTitle: "Done",
            dismissPlacement: .confirmationAction,
            size: .reading
        ) {
            List {
                // Paper chrome + quieter chapters (decisions 42, 49, 53) — keep
                // row accessibilityIdentifiers stable for UI tests.
                generalChapter(colors: colors)
                syncUnlockChapter(colors: colors)
                remindersSection(colors: colors)
                #if os(iOS)
                calendarSection(colors: colors)
                #endif
                dataSection(colors: colors)
                aboutChapter(colors: colors)
                if let email = model.accountEmail {
                    accountChapter(email: email, colors: colors)
                }
            }
            .listStyle(.plain)
            .dayrulePaperList(macScrollFill: colors.bg)
            #if os(iOS)
            // Chapter breathing room once system double rules are gone (decision 53 / 71).
            .listSectionSpacing(Tokens.Space.m)
            #endif
            // Keep Toggle / Picker terracotta, not system blue, on paper.
            .tint(colors.accent)
            // Animate only inline feedback — not Done-mode / sync ticks on open,
            // which made the Mac sheet feel like it paused before appearing.
            .dayruleAnimation(Motion.quick, value: unlockError)
            .dayruleAnimation(Motion.quick, value: reminderError)
            .dayruleAnimation(Motion.quick, value: importSummary)
            .dayruleAnimation(Motion.quick, value: importError)
            #if os(iOS)
            .dayruleAnimation(Motion.quick, value: calendarSummary)
            .dayruleAnimation(Motion.quick, value: calendarError)
            .sheet(isPresented: $showShare) {
                if let shareURL {
                    ShareSheet(items: [shareURL])
                }
            }
            .sheet(isPresented: $showCalendarImporter) {
                AppleCalendarImportSheet(model: model) { result in
                    calendarError = nil
                    calendarSummary = nil
                    switch result {
                    case .success(let n):
                        calendarSummary =
                            n == 0
                            ? "No upcoming events in those calendars."
                            : "Showing \(n) event\(n == 1 ? "" : "s") on Today and Scheduled."
                    case .failure(let error):
                        calendarError = error.localizedDescription
                    }
                }
            }
            #endif
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.json, .plainText],
                allowsMultipleSelection: false
            ) { result in
                importFile(result)
            }
            // iOS 26 hides `.cancel` on confirmationDialogs; an alert keeps
            // Cancel visible beside Sign Out.
            .alert(
                "Sign out of Dayrule?",
                isPresented: $confirmingSignOut
            ) {
                Button("Cancel", role: .cancel) {}
                    .accessibilityIdentifier("settings.signOut.cancel")
                Button("Sign Out", role: .destructive) { model.signOut() }
                    .accessibilityIdentifier("settings.signOut.confirm")
            } message: {
                Text(signOutMessage)
            }
            .onAppear {
                doneMode = model.store.entities.settings.moveToDone
            }
        }
    }

    // MARK: - Chapters

    private func generalChapter(colors: DayruleColors) -> some View {
        // Both helpers live in content rows (same insets). A Mac section footer
        // was indented further than the Appearance helper under the chips.
        DayruleFormSection {
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Text("Appearance")
                    .foregroundStyle(colors.text)
                AppearanceChips(selection: appearanceBinding, colors: colors)
                    .accessibilityIdentifier("settings.appearance")
                Text("Stays on this device.")
                    .font(DayruleType.helper)
                    .foregroundStyle(colors.textSecondary)
            }
            .accessibilityElement(children: .contain)
            #if os(iOS)
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Text("Text size")
                    .foregroundStyle(colors.text)
                TextSizeChips(selection: textSizeBinding, colors: colors)
                    .accessibilityIdentifier("settings.textSize")
                Text("Medium is the default. Stays on this device.")
                    .font(DayruleType.helper)
                    .foregroundStyle(colors.textSecondary)
            }
            .accessibilityElement(children: .contain)
            #endif
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Toggle(isOn: $soundsEnabled) {
                    Text("In-app sounds").foregroundStyle(colors.text)
                }
                .accessibilityIdentifier("settings.sounds")
                Text("Plays when you complete a to-do or clear Today or Inbox. Reminder sounds follow your notification settings.")
                    .font(DayruleType.helper)
                    .foregroundStyle(colors.textSecondary)
            }
            .accessibilityElement(children: .contain)
            #if os(iOS)
            Toggle(isOn: $hapticsEnabled) {
                Text("Haptics").foregroundStyle(colors.text)
            }
            .accessibilityIdentifier("settings.haptics")
            #endif
            VStack(alignment: .leading, spacing: Tokens.Space.s) {
                Picker(selection: doneModeBinding) {
                    Text("Immediately").tag(DoneMode.immediately)
                    Text("End of day").tag(DoneMode.daily)
                    Text("Manually").tag(DoneMode.manually)
                } label: {
                    Text("Move to Done").foregroundStyle(colors.text)
                }
                .accessibilityIdentifier("settings.doneMode")
                footerText(doneModeFooter, colors: colors)
                if doneMode == .manually {
                    Button("Move to Done now") {
                        model.moveToDoneNow()
                    }
                    .buttonStyle(.dayruleLink)
                    .accessibilityIdentifier("settings.logCompleted")
                }
            }
        } header: {
            DayruleSectionHeader(title: "General", surface: .sheet)
        }
        .dayruleSheetRow(colors: colors)
    }

    private func syncUnlockChapter(colors: DayruleColors) -> some View {
        DayruleFormSection {
            HStack(spacing: Tokens.Space.s) {
                Text("Sync")
                    .foregroundStyle(colors.text)
                Spacer(minLength: 0)
                // Isolated Observation so quiet sync polls don't rebuild Settings.
                SyncStatusChrome(model: model)
            }
            .accessibilityElement(children: .combine)
            SettingsSyncActions(model: model)
            unlockToggle(
                .biometric,
                title: "Unlock with \(model.biometryLabel)",
                isOn: biometricBinding,
                identifier: "settings.biometric",
                colors: colors
            )
            unlockToggle(
                .passkey,
                title: "Unlock with passkey",
                isOn: passkeyBinding,
                identifier: "settings.passkey",
                colors: colors
            )
        } header: {
            DayruleSectionHeader(title: "Sync & unlock", surface: .sheet)
        } footer: {
            SettingsSyncUnlockFooter(model: model, colors: colors)
        }
        .dayruleSheetRow(colors: colors)
    }

    @ViewBuilder
    private func unlockToggle(
        _ method: UnlockMethod,
        title: String,
        isOn: Binding<Bool>,
        identifier: String,
        colors: DayruleColors
    ) -> some View {
        HStack(spacing: Tokens.Space.s) {
            Toggle(isOn: isOn) {
                Text(title).foregroundStyle(colors.text)
            }
            .accessibilityIdentifier(identifier)
            .disabled(model.phase != .unlocked || unlockBusy != nil)
            if unlockBusy == method {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Working")
            }
        }
        if let unlockError, unlockError.method == method {
            inlineError(unlockError.message, colors: colors)
        }
    }

    private func remindersSection(colors: DayruleColors) -> some View {
        DayruleFormSection {
            Toggle(isOn: $remindersOn) {
                Text("Local reminders").foregroundStyle(colors.text)
            }
            .accessibilityIdentifier("settings.remindersEnabled")
            .onChange(of: remindersOn) { _, on in
                Task { await setRemindersEnabled(on) }
            }
            if let reminderError {
                inlineError(reminderError, colors: colors)
            }
            if remindersOn {
                Toggle(isOn: $showReminderTitles) {
                    Text("Show titles in notifications").foregroundStyle(colors.text)
                }
                .accessibilityIdentifier("settings.reminderTitles")
                .onChange(of: showReminderTitles) { _, on in
                    DeviceReminderPrefs.showTitles = on
                    model.scheduleRemindersIfUnlocked()
                }
            }
        } header: {
            DayruleSectionHeader(title: "Reminders", surface: .sheet)
        } footer: {
            footerText(
                remindersOn
                    ? "Local to this device. Titles in notifications are stored by the OS."
                    : "Local to this device — not email or browser push.",
                colors: colors
            )
        }
        .dayruleSheetRow(colors: colors)
    }

    #if os(iOS)
    private func calendarSection(colors: DayruleColors) -> some View {
        DayruleFormSection {
            if model.calendarOverlay.isActive {
                Text(calendarStatusLine)
                    .font(DayruleType.helper)
                    .foregroundStyle(colors.textSecondary)
                    .accessibilityIdentifier("settings.calendar.status")
            }
            Button {
                calendarError = nil
                showCalendarImporter = true
            } label: {
                Label(
                    model.calendarOverlay.isActive ? "Choose calendars…" : "Import from Apple Calendar…",
                    systemImage: "calendar"
                )
            }
            .buttonStyle(.dayruleLink)
            .accessibilityIdentifier("settings.calendar.import")
            if model.calendarOverlay.isActive {
                Button {
                    Task {
                        calendarError = nil
                        if let n = await model.refreshCalendarOverlay() {
                            calendarSummary =
                                n == 0
                                ? "No upcoming events in those calendars."
                                : "Showing \(n) event\(n == 1 ? "" : "s") on Today and Scheduled."
                        } else {
                            calendarError = "Couldn’t refresh calendars."
                        }
                    }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.dayruleLink)
                .accessibilityIdentifier("settings.calendar.refresh")
                Button {
                    model.calendarOverlay.clear()
                    calendarSummary = "Calendar overlay cleared."
                    calendarError = nil
                } label: {
                    Label("Clear", systemImage: "xmark.circle")
                }
                .buttonStyle(.dayruleLink)
                .accessibilityIdentifier("settings.calendar.clear")
            }
            if let calendarSummary {
                Text(calendarSummary)
                    .font(DayruleType.helper)
                    .foregroundStyle(colors.textSecondary)
                    .transition(.opacity)
            }
            if let calendarError {
                inlineError(calendarError, colors: colors)
            }
        } header: {
            DayruleSectionHeader(title: "Calendar", surface: .sheet)
        } footer: {
            footerText(
                "Show Apple Calendar events on Today and Scheduled. Events stay on this device — they are not synced and not written into your vault.",
                colors: colors
            )
        }
        .dayruleSheetRow(colors: colors)
    }

    private var calendarStatusLine: String {
        let n = model.calendarOverlay.events.count
        let from = model.calendarOverlay.sourceName.map { " from \($0)" } ?? ""
        if n == 0 {
            return "No upcoming events\(from)."
        }
        return "\(n) event\(n == 1 ? "" : "s")\(from)."
    }
    #endif

    private func dataSection(colors: DayruleColors) -> some View {
        DayruleFormSection {
            Button { beginExport(json: true) } label: {
                Label("Export JSON", systemImage: "curlybraces")
            }
            .buttonStyle(.dayruleLink)
            .accessibilityIdentifier("settings.exportJson")
            Button { beginExport(json: false) } label: {
                Label("Export Markdown", systemImage: "doc.plaintext")
            }
            .buttonStyle(.dayruleLink)
            .accessibilityIdentifier("settings.exportMarkdown")
            Button { showImporter = true } label: {
                Label("Import…", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.dayruleLink)
            .accessibilityIdentifier("settings.import")
            if let importSummary {
                Text(importSummary)
                    .font(DayruleType.helper)
                    .foregroundStyle(colors.textSecondary)
                    .transition(.opacity)
            }
            if let importError {
                inlineError(importError, colors: colors)
            }
        } header: {
            DayruleSectionHeader(title: "Your data", surface: .sheet)
        } footer: {
            footerText(
                "Exports aren’t encrypted. Unlock keys stay on this device.",
                colors: colors
            )
            .accessibilityIdentifier("settings.backupNote")
        }
        .dayruleSheetRow(colors: colors)
    }

    private func aboutChapter(colors: DayruleColors) -> some View {
        // Chapter “About” + row “Help” — avoid “Help” above “Help” (decision 58).
        DayruleFormSection {
            NavigationLink {
                HelpView(embedded: true)
            } label: {
                Text("Help")
            }
            .accessibilityIdentifier("settings.help")
            Text(aboutVersionLine)
                .font(DayruleType.helper)
                .foregroundStyle(colors.textSecondary)
                .accessibilityIdentifier("settings.about")
        } header: {
            DayruleSectionHeader(title: "About", surface: .sheet)
        }
        .dayruleSheetRow(colors: colors)
    }

    private func accountChapter(email: String, colors: DayruleColors) -> some View {
        DayruleFormSection {
            Text(email)
                .foregroundStyle(colors.textSecondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Signed in as")
                .accessibilityValue(email)
                .accessibilityIdentifier("settings.accountEmail")
            Button("Sign out", role: .destructive) {
                Task {
                    signOutHasPending = await model.hasPendingChanges()
                    confirmingSignOut = true
                }
            }
            .buttonStyle(.dayruleDestructive)
            .accessibilityIdentifier("settings.signOut")
            NavigationLink {
                DeleteAccountView(model: model, onDeleted: { dismiss() })
            } label: {
                Text("Delete account…")
                    .foregroundStyle(colors.deadline)
            }
            .accessibilityIdentifier("settings.delete")
        } header: {
            DayruleSectionHeader(title: "Account", surface: .sheet)
        } footer: {
            footerText("Sign out keeps lists encrypted on this device.", colors: colors)
        }
        .dayruleSheetRow(colors: colors)
    }

    private var aboutVersionLine: String {
        var line = BuildInfo.aboutVersionLine
        if BuildInfo.gitCommit != "unknown" {
            line += " · \(BuildInfo.gitCommit)"
        }
        return line
    }

    // MARK: - Pieces

    private var doneModeFooter: String {
        // Membership only — completedAt stays; Today/Done selectors refilter
        // (web `lists.isInDone`). Refresh applies when Settings closes.
        switch doneMode {
        case .immediately:
            "Completed items leave Today and other open lists straight away."
        case .daily:
            "Completed items stay on open lists until the next day, then move to Done."
        case .manually:
            "Completed items stay on open lists until you press Move to Done now."
        }
    }

    private func footerText(_ text: String, colors: DayruleColors) -> some View {
        Text(text)
            .font(DayruleType.helper)
            .foregroundStyle(colors.textSecondary)
            .lineLimit(nil)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func inlineError(_ text: String, colors: DayruleColors) -> some View {
        Text(text)
            .font(DayruleType.error)
            .foregroundStyle(colors.deadline)
            .fixedSize(horizontal: false, vertical: true)
            .transition(.dayruleInlineError)
    }

    /// Warns about unsent changes only when the outbox (read as the dialog opens) has any.
    private var signOutMessage: String {
        if signOutHasPending {
            return "Changes that haven’t synced stay encrypted on this device and sync after your next sign-in."
        }
        return "Your lists stay encrypted on this device. Sign-in details are cleared — use your email and password to open them again."
    }

    // MARK: - Actions

    private func beginExport(json: Bool) {
        do {
            let text: String
            let name: String
            if json {
                text = try Exchange.exportJson(model.entities, now: Date())
                name = "dayrule-export.json"
            } else {
                text = Exchange.exportMarkdown(model.entities, now: Date())
                name = "dayrule-export.md"
            }
            importError = nil
            #if os(iOS)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try Data(text.utf8).write(to: url, options: .atomic)
            shareURL = url
            showShare = true
            #else
            let panel = NSSavePanel()
            panel.nameFieldStringValue = name
            panel.allowedContentTypes = [json ? .json : .plainText]
            panel.begin { response in
                guard response == .OK, let url = panel.url else { return }
                do {
                    try Data(text.utf8).write(to: url, options: .atomic)
                } catch {
                    importError = error.localizedDescription
                }
            }
            #endif
        } catch {
            importError = error.localizedDescription
        }
    }

    private func importFile(_ result: Result<[URL], Error>) {
        importError = nil
        importSummary = nil
        do {
            let urls = try result.get()
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let text = try String(contentsOf: url, encoding: .utf8)
            let data = try Exchange.parseImport(text)
            let counts = model.store.run("Import") { d, env in
                Commands.importData(d, env, data)
            }
            model.noteEntitiesChanged()
            importSummary =
                "Imported \(counts.todos) to-dos, \(counts.projects) projects, \(counts.areas) areas."
        } catch let err as Exchange.ImportError {
            importError = err.message
        } catch {
            importError = error.localizedDescription
        }
    }

    private var doneModeBinding: Binding<DoneMode> {
        Binding(
            get: { doneMode },
            set: { mode in
                guard mode != doneMode else { return }
                doneMode = mode
                model.setMoveToDone(mode)
            }
        )
    }

    private var biometricBinding: Binding<Bool> {
        Binding(
            get: { model.biometricUnlockAvailable },
            set: { on in
                Task {
                    await changeUnlock(.biometric, enabled: on) {
                        let error = await model.setBiometricUnlock(enabled: on)
                        return (model.biometricUnlockAvailable, error)
                    }
                }
            }
        )
    }

    private var passkeyBinding: Binding<Bool> {
        Binding(
            get: { model.passkeyUnlockAvailable },
            set: { on in
                Task {
                    await changeUnlock(.passkey, enabled: on) {
                        let error = await model.setPasskeyUnlock(enabled: on)
                        return (model.passkeyUnlockAvailable, error)
                    }
                }
            }
        )
    }

    /// Runs one unlock change with an in-flight spinner. `apply` returns the resulting
    /// state and AppModel's failure message, shown under the toggle.
    private func changeUnlock(
        _ method: UnlockMethod,
        enabled: Bool,
        apply: () async -> (isOn: Bool, error: String?)
    ) async {
        guard unlockBusy == nil else { return }
        unlockError = nil
        unlockBusy = method
        let result = await apply()
        unlockBusy = nil
        if result.isOn != enabled {
            let fallback = enabled ? "Couldn’t turn this on." : "Couldn’t turn this off."
            unlockError = UnlockError(method: method, message: result.error ?? fallback)
        }
    }

    private func setRemindersEnabled(_ on: Bool) async {
        if on {
            // Cleared here only: a refusal flips the toggle back off, which re-enters
            // with `on == false` and must not wipe the message.
            reminderError = nil
            let ok = await ReminderScheduler.requestAuthorization()
            DeviceReminderPrefs.enabled = ok
            remindersOn = ok
            if !ok {
                reminderError = "Notifications aren’t allowed for Dayrule."
            } else {
                model.scheduleRemindersIfUnlocked()
            }
        } else {
            DeviceReminderPrefs.enabled = false
            await ReminderScheduler.clearAll()
        }
        #if os(iOS)
        ReminderBackgroundRefresh.scheduleIfNeeded()
        #endif
    }
}

/// Several footer paragraphs. Reports its full height so Mac grouped forms don't
/// under-measure it and overlap the row above.
private struct FooterStack<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Sync now / sign-in actions — owns Observation of sync flags so the rest of
/// Settings doesn’t rebuild on every quiet poll.
private struct SettingsSyncActions: View {
    @Bindable var model: AppModel

    var body: some View {
        if model.needsServerSignIn {
            Button("Sign in to sync") {
                model.showSignInGate()
            }
            .buttonStyle(.dayruleLink)
            .accessibilityIdentifier("settings.signInToSync")
        }
        Button {
            Task { await model.syncNow() }
        } label: {
            DayruleBusyLabel(title: "Sync now", busyTitle: "Syncing…", busy: model.syncStatus == .syncing)
        }
        .buttonStyle(.dayruleLink)
        .disabled(model.syncStatus == .syncing || model.needsServerSignIn)
        .accessibilityIdentifier("settings.syncNow")
    }
}

private struct SettingsSyncUnlockFooter: View {
    @Bindable var model: AppModel
    var colors: DayruleColors

    var body: some View {
        let status = model.syncStatus
        let showDetail = status.label != status.shortLabel
        FooterStack {
            if showDetail {
                Text(status.label)
                    .font(DayruleType.helper)
                    .foregroundStyle(status.tone == .deadline ? colors.deadline : colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            Text(
                model.needsServerSignIn
                    ? "Unlocked offline — edits stay here until you sign in."
                    : "Unlock methods stay on this device."
            )
            .font(DayruleType.helper)
            .foregroundStyle(colors.textSecondary)
            .lineLimit(nil)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Paper chips for System / Light / Dark (PLAN decision 49) — not a system
/// segmented control.
private struct AppearanceChips: View {
    @Binding var selection: AppearancePreference
    var colors: DayruleColors

    var body: some View {
        HStack(spacing: Tokens.Space.s) {
            ForEach(AppearancePreference.allCases) { pref in
                SettingsChoiceChip(
                    title: pref.title,
                    selected: selection == pref,
                    colors: colors,
                    identifier: "settings.appearance.\(pref.rawValue)"
                ) {
                    selection = pref
                }
            }
        }
    }
}

#if os(iOS)
/// Paper chips for Small / Medium / Large list text (iOS only).
private struct TextSizeChips: View {
    @Binding var selection: TextSizePreference
    var colors: DayruleColors

    var body: some View {
        HStack(spacing: Tokens.Space.s) {
            ForEach(TextSizePreference.allCases) { pref in
                SettingsChoiceChip(
                    title: pref.title,
                    selected: selection == pref,
                    colors: colors,
                    identifier: "settings.textSize.\(pref.rawValue)"
                ) {
                    selection = pref
                }
            }
        }
    }
}
#endif

private struct SettingsChoiceChip: View {
    var title: String
    var selected: Bool
    var colors: DayruleColors
    var identifier: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .dayruleRowTitle(.medium)
                .foregroundStyle(selected ? colors.accent : colors.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Tokens.Space.s)
                .background(
                    RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous)
                        .fill(selected ? colors.selectedRow : colors.sidebarWash)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous)
                        .strokeBorder(
                            selected
                                ? colors.accent.opacity(colors.increasedContrast ? 0.7 : 0.45)
                                : colors.hairline,
                            lineWidth: colors.increasedContrast ? 1.5 : 1
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

/// Delete lives one step off Account so the chapter stays calm (decision 49).
private struct DeleteAccountView: View {
    @Bindable var model: AppModel
    var onDeleted: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var password = ""
    @State private var confirm = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        List {
            DayruleFormSection {
                SecureField(
                    "Password",
                    text: $password,
                    prompt: Text("Password").foregroundStyle(colors.textSecondary)
                )
                .dayruleBareField(colors: colors)
                .dayruleAutofillPassword()
                .accessibilityIdentifier("settings.delete.password")
                TextField(
                    "Type DELETE to confirm",
                    text: $confirm,
                    prompt: Text("Type DELETE to confirm").foregroundStyle(colors.textSecondary)
                )
                .dayruleBareField(colors: colors)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .accessibilityIdentifier("settings.delete.confirm")
                if let error {
                    Text(error)
                        .font(DayruleType.error)
                        .foregroundStyle(colors.deadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.dayruleInlineError)
                }
                Button(role: .destructive) {
                    Task { await runDelete() }
                } label: {
                    DayruleBusyLabel(title: "Delete account", busyTitle: "Deleting…", busy: busy)
                }
                .buttonStyle(.dayruleDestructive)
                .disabled(busy || password.isEmpty || confirm != "DELETE")
                .accessibilityIdentifier("settings.delete.confirmButton")
            } footer: {
                Text("Removes your account and to-dos on the server and this device. It can’t be undone.")
                    .font(DayruleType.helper)
                    .foregroundStyle(colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .dayruleSheetRow(colors: colors)
        }
        .listStyle(.plain)
        .tint(colors.accent)
        .settingsPushedPage(title: "Delete account")
    }

    private func runDelete() async {
        error = nil
        guard confirm == "DELETE" else {
            error = "Type DELETE to confirm."
            return
        }
        busy = true
        let ok = await model.deleteAccount(password: password)
        busy = false
        if ok {
            password = ""
            confirm = ""
            onDeleted()
        } else {
            error = model.errorMessage ?? "Couldn’t delete the account."
        }
    }
}
