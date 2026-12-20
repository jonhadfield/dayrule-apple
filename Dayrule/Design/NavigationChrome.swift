import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

#if os(iOS)
/// One-time nav bar appearance: Fraunces titles, cream bar, no hairline shadow (PLAN §6.2).
/// Colours are dynamic `UIColor`s, so a light/dark switch never leaves stale ink.
enum DayruleNavAppearance {
    @MainActor
    static func configure() {
        let appearance = UINavigationBarAppearance()
        if #available(iOS 26, *) {
            // An opaque bar paints over the large title on iOS 26; the paper
            // behind the list shows through and the system draws the scroll edge.
            appearance.configureWithTransparentBackground()
        } else {
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor {
                $0.userInterfaceStyle == .dark ? UIColor(Tokens.Dark.bg) : UIColor(Tokens.Light.bg)
            }
        }
        appearance.shadowColor = .clear
        let ink = UIColor {
            $0.userInterfaceStyle == .dark ? UIColor(Tokens.Dark.text) : UIColor(Tokens.Light.text)
        }
        appearance.largeTitleTextAttributes = [
            .font: DayruleFont.uiFont(.largeTitle, size: 34),
            .foregroundColor: ink,
        ]
        appearance.titleTextAttributes = [
            .font: DayruleFont.uiFont(.headline, size: 17),
            .foregroundColor: ink,
        ]
        let nav = UINavigationBar.appearance()
        nav.standardAppearance = appearance
        nav.scrollEdgeAppearance = appearance
        nav.compactAppearance = appearance
    }
}
#endif

/// Paper nav chrome for list screens. The bar appearance itself is set once via
/// `DayruleNavAppearance.configure()`; titles are drawn by `dayrulePageTitle`
/// (system large titles scroll with the list and must not be enabled here).
struct DayruleListNavChrome: ViewModifier {
    var colors: DayruleColors

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .modifier(PaperBarBackground(colors: colors))
            #elseif os(macOS)
            .toolbar(removing: .title)
            // Clear the unified toolbar so the sidebar’s containerBackground can
            // reach the traffic lights; detail paper fills via ignoresSafeArea.
            .toolbarBackground(.hidden, for: .windowToolbar)
            .background(colors.bg.ignoresSafeArea())
            #endif
    }
}

#if os(iOS)
/// iOS 18 keeps the opaque paper bar. On iOS 26 a forced bar background can
/// fight the scroll edge, so the bar stays clear there.
private struct PaperBarBackground: ViewModifier {
    var colors: DayruleColors

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
        } else {
            content
                .toolbarBackground(colors.bg, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        }
    }
}
#endif

/// Page title: Fraunces over one paper hairline, optional list icon (web ListShell).
struct DayrulePageTitle: View {
    let title: String
    var systemImage: String? = nil
    var iconTint: Color? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: String, systemImage: String? = nil, iconTint: Color? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.iconTint = iconTint
    }

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        DayrulePageTitleChrome(leading: titleChromeLeading) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Tokens.Space.s) {
                        pageTitleIcon(colors)
                        pageTitleLabel(colors)
                    }
                } else {
                    HStack(alignment: .center, spacing: Tokens.Space.m) {
                        pageTitleIcon(colors)
                        pageTitleLabel(colors)
                    }
                }
            }
        }
    }

    /// Icon titles share the checkbox leading slot so the glyph centre sits on
    /// the mark column. Text-only titles stay on the checkbox circle’s left edge.
    private var titleChromeLeading: CGFloat {
        systemImage == nil ? Tokens.pageMarkLeading : Tokens.pageChromeLeading
    }

    @ViewBuilder
    private func pageTitleIcon(_ colors: DayruleColors) -> some View {
        if let systemImage {
            // Same slot as `DayruleCheckbox` / web `RowLeading`: centre the
            // list glyph on the checkbox. Mac `sun.max` / `tray` are wider than
            // the 24pt slot, so the image sits in an overlay and may overflow.
            Color.clear
                .frame(width: Tokens.rowLeadingSlot, height: Tokens.rowLeadingSlot)
                .overlay {
                    Image(systemName: systemImage)
                        .font(.title.weight(.semibold))
                        .foregroundStyle(iconTint ?? colors.text)
                        .fixedSize()
                }
                .accessibilityHidden(true)
        }
    }

    private func pageTitleLabel(_ colors: DayruleColors) -> some View {
        Text(title)
            .font(DayruleType.pageTitle)
            .tracking(DayruleType.titleTracking)
            .foregroundStyle(colors.text)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
            .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.85 : 1)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Area / project heading: the page title *is* the rename field (web ListShell).
struct DayruleEditablePageTitle: View {
    @Binding var text: String
    var prompt: String
    var accessibilityLabel: String
    var identifier: String
    var focused: FocusState<Bool>.Binding
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        DayrulePageTitleChrome {
            TextField(
                "",
                text: $text,
                prompt: Text(prompt).foregroundStyle(colors.textSecondary)
            )
            .font(DayruleType.pageTitle)
            .tracking(DayruleType.titleTracking)
            .dayruleBareField(colors: colors)
            .focused(focused)
            .dayruleClearFieldEditor(isFocused: focused.wrappedValue)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(identifier)
        }
    }
}

private struct DayrulePageTitleChrome<Content: View>: View {
    var leading: CGFloat = Tokens.pageMarkLeading
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        // One paper hairline under the title. Hosted via overlay (not
        // `safeAreaInset`) so AppKit does not paint a second rule under the
        // chrome — that stack was the Mac double underline.
        VStack(alignment: .leading, spacing: 0) {
            content
                // A few points tighter to the paper hairline (was `Space.s`).
                .padding(.bottom, Tokens.Space.xs)
            colors.hairline.frame(height: 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Icon titles use the leading-slot rail so the glyph centre matches the
        // checkbox. Text-only titles stay on the circle’s left edge. Overlay
        // chrome sits in the list’s bounds; Mac plain Lists already include the
        // system leading in that origin. iOS also adds the reading-column
        // margin so wide windows keep title and rows together.
        .dayruleListChromePadding(leading)
        #if os(macOS)
        // Dense sidebar rows pad glyphs below the selection wash; match that
        // inset so Fraunces caps line up with Inbox/Today *text*, not the bar.
        .padding(.top, Tokens.Space.s - Tokens.Space.xxs)
        #else
        // A few points under the compact toolbar (was `s − xxs`).
        .padding(.top, Tokens.Space.xs)
        #endif
        .background(colors.bg)
    }
}

/// Mac page title above the list without `safeAreaInset` (avoids the system
/// rule that stacked under our paper hairline).
private struct DayruleMacPageTitleOverlay<Title: View>: ViewModifier {
    @ViewBuilder var title: () -> Title
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var titleHeight: CGFloat = 56
    func body(content: Content) -> some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        content
            // No lift into the toolbar — cap-height should match sidebar *label*
            // ink (Inbox), not the row wash / window chrome above it.
            .padding(.top, titleHeight)
            // Padding alone is clear — the translucent Mac toolbar then reads as
            // a white bar. Paint paper through the reserved title band.
            .background(colors.bg)
            .overlay(alignment: .top) {
                title()
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { height in
                        if height > 0, abs(height - titleHeight) > 0.5 {
                            titleHeight = height
                        }
                    }
            }
    }
}

/// Toolbar glyph on paper: sidebar fill + secondary ring (not white Liquid Glass).
struct DayruleToolbarGlyph: View {
    let systemImage: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        Image(systemName: systemImage)
            .font(.body.weight(.medium))
            .foregroundStyle(colors.text)
            .frame(width: 30, height: 30)
            // `sidebar` is a step darker than page `bg`; ring uses secondary ink
            // so the outline stays visible on cream (hairline was too quiet).
            .background(colors.sidebar, in: Circle())
            .overlay {
                Circle().strokeBorder(colors.textSecondary.opacity(0.45), lineWidth: 1)
            }
            .accessibilityHidden(true)
    }
}

private struct DayrulePageTitleModifier: ViewModifier {
    let title: String
    var systemImage: String?
    var iconTint: Color?

    func body(content: Content) -> some View {
        #if os(macOS)
        content.modifier(DayruleMacPageTitleOverlay {
            DayrulePageTitle(title, systemImage: systemImage, iconTint: iconTint)
        })
        #elseif os(iOS)
        // Match web ListShell (icon + Fraunces). Clear the system title so it
        // cannot scroll/collapse under the pinned Fraunces chrome.
        content
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .safeAreaInset(edge: .top, spacing: 0) {
                DayrulePageTitle(title, systemImage: systemImage, iconTint: iconTint)
            }
        #else
        content
        #endif
    }
}

private struct DayruleEditablePageTitleModifier: ViewModifier {
    @Binding var text: String
    var prompt: String
    var accessibilityLabel: String
    var identifier: String
    var focused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            // Editable Fraunces heading replaces the system title slot.
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .safeAreaInset(edge: .top, spacing: 0) {
                DayruleEditablePageTitle(
                    text: $text,
                    prompt: prompt,
                    accessibilityLabel: accessibilityLabel,
                    identifier: identifier,
                    focused: focused
                )
            }
            #elseif os(macOS)
            .modifier(DayruleMacPageTitleOverlay {
                DayruleEditablePageTitle(
                    text: $text,
                    prompt: prompt,
                    accessibilityLabel: accessibilityLabel,
                    identifier: identifier,
                    focused: focused
                )
            })
            #endif
    }
}

extension ToolbarContent {
    /// Drops the Liquid Glass shared pill behind a toolbar item (macOS 26+ / iOS 26+).
    /// CI still builds with Xcode 16.4, whose SDK lacks `sharedBackgroundVisibility`
    /// — `#available` alone still type-checks the symbol. Gate the call on
    /// `compiler(>=6.2)` (Xcode 26+ / Swift 6.2+) so 16.4 keeps a no-op.
    @ToolbarContentBuilder
    func dayruleHideToolbarGlass() -> some ToolbarContent {
        #if compiler(>=6.2)
        if #available(macOS 26.0, iOS 26.0, *) {
            self.sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

extension View {
    func dayruleListNavChrome(colors: DayruleColors) -> some View {
        modifier(DayruleListNavChrome(colors: colors))
    }

    /// Fraunces page title (Mac overlay / iOS top inset). Optional list icon matches web.
    func dayrulePageTitle(
        _ title: String,
        systemImage: String? = nil,
        iconTint: Color? = nil
    ) -> some View {
        modifier(DayrulePageTitleModifier(title: title, systemImage: systemImage, iconTint: iconTint))
    }

    /// Fraunces page title is the rename field (web ListShell). Suppresses the
    /// large nav title on iOS so the name is not drawn twice.
    func dayruleEditablePageTitle(
        text: Binding<String>,
        prompt: String,
        accessibilityLabel: String,
        identifier: String,
        focused: FocusState<Bool>.Binding
    ) -> some View {
        modifier(
            DayruleEditablePageTitleModifier(
                text: text,
                prompt: prompt,
                accessibilityLabel: accessibilityLabel,
                identifier: identifier,
                focused: focused
            )
        )
    }
}
