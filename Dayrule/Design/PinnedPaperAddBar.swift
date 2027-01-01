import SwiftUI

/// Sticky paper Add under the scrolling rows (decision 64 / 76).
/// Owns focus so parent lists don’t rebuild on every keystroke when paired
/// with an `@Observable` draft store (list Add) or a local `@State` binding.
/// While focused, shows Today / Tomorrow / Backlog / Not now chips so When
/// can land without opening the When sheet.
struct PinnedPaperAddBar: View {
    @Binding var title: String
    var colors: DayruleColors
    var focusNonce: Int = 0
    /// Applied when `focusNonce` bumps (Mac New To-Do for Today / Tomorrow).
    var seedWhen: AddWhenChoice? = nil
    var keepFocusAfterSubmit: Bool = true
    var fieldIdentifier: String = "list.addField"
    var buttonIdentifier: String = "list.addButton"
    /// `when` is set when a chip was chosen (or tapped with a title).
    var onSubmit: (_ title: String, _ when: AddWhenChoice?) -> Void
    /// Fired when a chip choice changes without submitting Add.
    var onWhenChipChange: (() -> Void)? = nil

    @FocusState private var focused: Bool
    @State private var pendingWhen: AddWhenChoice?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canAdd: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showWhenChips: Bool {
        focused || pendingWhen != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showWhenChips {
                AddWhenChips(
                    colors: colors,
                    selected: pendingWhen,
                    submitsImmediately: canAdd
                ) { choice in
                    selectWhen(choice)
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
            }

            PaperAddRow(
                title: $title,
                canAdd: canAdd,
                keepFocusAfterSubmit: keepFocusAfterSubmit,
                ruled: false,
                focus: $focused,
                fieldIdentifier: fieldIdentifier,
                buttonIdentifier: buttonIdentifier
            ) {
                submit(when: pendingWhen)
            }
        }
        .dayruleAnimation(Motion.quick, value: showWhenChips)
        // `RuledRow.listRowInsets` are no-ops outside a List — restore chrome
        // inset so the disc lines up with checkboxes (decision 19 / 68).
        // Title / banner use `pageMarkLeading` (chrome + circle-left pad).
        .dayruleListChromePadding(Tokens.pageChromeLeading)
        #if os(macOS)
        // Idle height matches the New List footer; chips grow the shelf.
        .frame(minHeight: Tokens.macBottomChromeHeight, alignment: .bottom)
        #endif
        // Sidebar-tinted shelf — the list’s last hairline is the only rule above
        // Add (a second top hairline stacked as a double line; decision 64 / 71).
        .background(colors.sidebar)
        .accessibilityElement(children: .contain)
        .onChange(of: focusNonce) { _, _ in
            pendingWhen = seedWhen
            focused = true
        }
        .onChange(of: focused) { _, isFocused in
            #if os(macOS)
            if isFocused {
                MacSidebarFocus.yieldToAdd()
            }
            #endif
            if !isFocused, !canAdd {
                pendingWhen = nil
            }
        }
    }

    private func selectWhen(_ choice: AddWhenChoice) {
        if canAdd {
            submit(when: choice)
            return
        }
        let next = pendingWhen == choice ? nil : choice
        if next != pendingWhen {
            onWhenChipChange?()
        }
        pendingWhen = next
        focused = true
    }

    private func submit(when: AddWhenChoice?) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onSubmit(trimmed, when)
        pendingWhen = nil
    }
}
