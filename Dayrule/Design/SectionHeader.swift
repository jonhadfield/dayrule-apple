import SwiftUI

/// One section header for lists and sheets: paper background (stays on paper when
/// pinned), hairline beneath, header trait. In a sidebar it keeps the sidebar's own
/// insets and surface instead.
struct DayruleSectionHeader: View {
    enum Tone {
        case muted, accent, later, deadline
    }

    enum Surface {
        /// Plain lists (Inbox / Today / Scheduled / org pages): `rowInset` rail.
        case page
        /// Settings and picker sheets: `sheetInset` rail (decision 58 / 68).
        case sheet
        /// iPad / Mac sidebar: no fill or hairline, sidebar insets.
        case sidebar
    }

    enum Style {
        /// Uppercased by the view; callers pass mixed-case strings.
        case caps
        case sentence
        case serif
    }

    enum TrailingPlacement {
        /// Immediately after the title (Scheduled day number + weekday).
        case adjacent
        /// Pushed to the trailing edge of the row.
        case edge
    }

    let title: String
    var tone: Tone = .muted
    var style: Style = .sentence
    /// Secondary text beside or opposite the title (e.g. weekday on Scheduled).
    var trailing: AnyView? = nil
    var trailingPlacement: TrailingPlacement = .edge
    var surface: Surface = .page

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        let row = HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s) {
            styledTitle
                .foregroundStyle(toneColor(colors))
                .accessibilityAddTraits(.isHeader)
            if let trailing {
                if trailingPlacement == .edge {
                    Spacer(minLength: 0)
                }
                trailing
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        switch surface {
        case .page:
            pageChrome(row, colors: colors)
        case .sheet:
            sheetChrome(row, colors: colors)
        case .sidebar:
            row
        }
    }

    private func pageChrome(_ row: some View, colors: DayruleColors) -> some View {
        // Mac lists stay unpadded; keep header rail at `rowInset` so it matches
        // `RuledRow`. iOS 18 compact rows sit `iosCompactListSystemLeading`
        // further in than zero-inset headers.
        chrome(row, colors: colors, inset: pageHeaderInset)
    }

    private var pageHeaderInset: CGFloat {
        #if os(iOS)
        if horizontalSizeClass != .regular {
            return Tokens.rowInset + Tokens.iosCompactListSystemLeading
        }
        #endif
        return Tokens.rowInset
    }

    private func sheetChrome(_ row: some View, colors: DayruleColors) -> some View {
        // Match `DayruleSheetHeader`. On macOS, Section headers already share
        // the sheet List’s system inset; extra padding here sat chapter titles
        // further in than the rows (decision 58). Row pad lives on
        // `dayruleSheetRow`.
        chrome(row, colors: colors, inset: Tokens.sheetInset)
    }

    private func chrome(_ row: some View, colors: DayruleColors, inset: CGFloat) -> some View {
        #if os(macOS)
        // 12 + 8 = same 20pt vertical chrome as the old 14+6, on the 8pt grid.
        row
            .padding(.top, Tokens.Space.m)
            .padding(.bottom, Tokens.Space.s)
            .listRowInsets(EdgeInsets(top: 0, leading: inset, bottom: 0, trailing: inset))
            .listRowSeparator(.hidden)
            .listRowBackground(
                DayrulePaperRowBackground(
                    fill: colors.bg,
                    hairline: colors.hairline,
                    showsHairline: true
                )
            )
        #else
        row
            .padding(.leading, inset)
            .padding(.trailing, inset)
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
        #endif
    }

    @ViewBuilder
    private var styledTitle: some View {
        switch style {
        case .caps:
            Text(title)
                .font(DayruleType.sectionHeader)
                .textCase(.uppercase)
                .tracking(0.6)
        case .sentence:
            Text(title)
                .font(DayruleType.sectionHeader)
                .textCase(nil)
        case .serif:
            Text(title)
                .font(DayruleType.sectionSerif)
                .textCase(nil)
        }
    }

    private func toneColor(_ colors: DayruleColors) -> Color {
        switch tone {
        case .muted: colors.textSecondary
        case .accent: colors.accent
        case .later: colors.later
        case .deadline: colors.deadline
        }
    }
}

/// Form section whose footer always shows in full. Mac grouped forms under-measure
/// multi-line footers, which then truncate or overlap the rows around them, so on
/// macOS the footer becomes the section's last, unruled row.
///
/// System list/section separators stay hidden: `DayruleSectionHeader` already draws
/// one hairline under the chapter title, and stacking both looked like double rules
/// (PLAN decision 53).
struct DayruleFormSection<Content: View, Header: View, Footer: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var header: Header
    @ViewBuilder var footer: Footer
    private let showsFooter: Bool

    init(
        @ViewBuilder content: () -> Content,
        @ViewBuilder header: () -> Header,
        @ViewBuilder footer: () -> Footer
    ) {
        self.content = content()
        self.header = header()
        self.footer = footer()
        self.showsFooter = true
    }

    var body: some View {
        #if os(macOS)
        Section {
            content
            if showsFooter {
                // No custom listRowInsets — match sibling content rows. Forcing a
                // leading inset indented footers past in-row helpers.
                footer
                    .listRowSeparator(.hidden)
                    .padding(.top, Tokens.Space.xs)
                    .padding(.bottom, Tokens.Space.s)
                    .padding(.horizontal, Tokens.macSheetRowLeading)
                    .listRowInsets(EdgeInsets())
            }
        } header: {
            header
        }
        .listSectionSeparator(.hidden)
        .listRowSeparator(.hidden)
        #else
        Section {
            content
        } header: {
            header
        } footer: {
            if showsFooter { footer }
        }
        .listSectionSeparator(.hidden)
        .listRowSeparator(.hidden)
        #endif
    }
}

extension DayruleFormSection where Header == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(content: content, header: { EmptyView() }, footer: footer)
    }
}

extension DayruleFormSection where Footer == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header) {
        self.content = content()
        self.header = header()
        self.footer = EmptyView()
        self.showsFooter = false
    }
}
