import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum DayruleFont {
    static let serifFamily = "Fraunces"

    /// Named instances of the bundled variable font. The family name alone resolves
    /// to the default (Regular) instance and ignores weight, so always go by PostScript name.
    private static func postScriptName(for w: Font.Weight) -> String {
        switch w {
        case .regular: "Fraunces-Regular"
        case .bold, .heavy, .black: "Fraunces-Bold"
        default: "Fraunces-SemiBold"
        }
    }

    static let serifAvailable: Bool = {
        #if canImport(UIKit)
        UIFont(name: "Fraunces-SemiBold", size: 12) != nil
        #elseif canImport(AppKit)
        NSFont(name: "Fraunces-SemiBold", size: 12) != nil
        #else
        false
        #endif
    }()

    static func serif(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        guard serifAvailable else { return .system(style, design: .serif).weight(weight) }
        return .custom(postScriptName(for: weight), size: size(for: style), relativeTo: style)
    }

    static func brand() -> Font {
        guard serifAvailable else { return .system(.largeTitle, design: .serif).weight(.semibold) }
        return .custom("Fraunces-SemiBold", size: 34, relativeTo: .largeTitle)
    }

    static func listTitle() -> Font {
        guard serifAvailable else { return .system(.title, design: .serif).weight(.semibold) }
        return .custom("Fraunces-SemiBold", size: 30, relativeTo: .title)
    }

    #if os(iOS)
    /// Dynamic Type scaled Fraunces SemiBold for UIKit chrome (nav bar titles).
    static func uiFont(_ textStyle: UIFont.TextStyle, size: CGFloat) -> UIFont {
        let base = UIFont(name: "Fraunces-SemiBold", size: size) ?? .systemFont(ofSize: size, weight: .semibold)
        return UIFontMetrics(forTextStyle: textStyle).scaledFont(for: base)
    }
    #endif

    private static func size(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 30
        case .title2: 22
        case .title3: 20
        case .headline: 17
        case .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 17
        }
    }
}

/// Dense layout (PLAN §6.2 / §6.5): Mac always; iOS when `horizontalSizeClass`
/// is regular (iPad / Duo open). Phone compact stays Dynamic Type body.
private struct DayruleDenseLayoutKey: EnvironmentKey {
    #if os(macOS)
    static let defaultValue = true
    #else
    static let defaultValue = false
    #endif
}

private struct DayruleReadingMarginKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private struct DayruleLeadingListRailKey: EnvironmentKey {
    static let defaultValue = false
}

private struct DayruleTextSizeBumpKey: EnvironmentKey {
    /// iOS Settings text size; Mac stays on the shipped baseline (0).
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// 15pt row type + 36pt row min-height (web desktop / Mac).
    var dayruleDenseLayout: Bool {
        get { self[DayruleDenseLayoutKey.self] }
        set { self[DayruleDenseLayoutKey.self] = newValue }
    }

    /// Extra horizontal inset that centres the reading column on wide windows
    /// (PLAN decision 68). Page titles and selection chrome read this too.
    var dayruleReadingMargin: CGFloat {
        get { self[DayruleReadingMarginKey.self] }
        set { self[DayruleReadingMarginKey.self] = newValue }
    }

    /// True when a split sidebar sits beside the detail column. Lists then
    /// stay on the leading rail instead of centering a reading column.
    var dayruleLeadingListRail: Bool {
        get { self[DayruleLeadingListRailKey.self] }
        set { self[DayruleLeadingListRailKey.self] = newValue }
    }

    /// Extra points on fixed list type (iOS Small/Medium/Large). 0 on Mac.
    var dayruleTextSizeBump: CGFloat {
        get { self[DayruleTextSizeBumpKey.self] }
        set { self[DayruleTextSizeBumpKey.self] = newValue }
    }
}

/// Horizontal inset for chrome that sits outside a list (title, Add, banner,
/// selection). iOS lists already take `dayruleReadingMargin` via
/// `contentMargins`; this adds the same margin so chrome stays on the reading
/// column. iPad regular lists add `iosRegularListSystemLeading`. iOS 18
/// compact lists add `iosCompactListSystemLeading`. Mac chrome uses the base
/// inset only. Mac detail lists stay on the leading rail.
private struct DayruleListChromePadding: ViewModifier {
    var base: CGFloat
    @Environment(\.dayruleReadingMargin) private var readingMargin
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    func body(content: Content) -> some View {
        #if os(macOS)
        content.padding(.horizontal, base)
        #else
        let extra = horizontalSizeClass == .regular
            ? Tokens.iosRegularListSystemLeading
            : Tokens.iosCompactListSystemLeading
        content.padding(.horizontal, base + extra + readingMargin)
        #endif
    }
}

extension View {
    func dayruleListChromePadding(_ base: CGFloat) -> some View {
        modifier(DayruleListChromePadding(base: base))
    }

}

/// Type roles (PLAN §6.2). List row/link titles use 16pt (+ iOS text-size bump)
/// except at accessibility Dynamic Type sizes, which use scalable body.
/// Fixed-size roles also honour system Bold Text via `legibilityWeight` in the
/// view modifiers.
///
/// Glyphs inside meta text (bell, repeat, notes) use the same font as the text
/// plus `.imageScale(.small)`, never a fixed point size.
enum DayruleType {
    /// Shipped baseline for list titles (iOS Small / Mac).
    static let rowTitleBase: CGFloat = 16
    /// Shipped baseline for chips / meta (iOS Small / Mac).
    static let metaBase: CGFloat = 14
    /// Dense body baseline (Mac / iPad regular).
    static let denseBodyBase: CGFloat = 15

    static var brand: Font { DayruleFont.brand() }
    static var pageTitle: Font { DayruleFont.listTitle() }
    static var sheetTitle: Font { DayruleFont.serif(.title3) }
    static var sectionSerif: Font { DayruleFont.serif(.headline) }

    static let sectionHeader: Font = .footnote.weight(.semibold)
    /// Prefer `View.dayruleRowTitle()`. Static default is the Small / Mac size.
    static let rowTitle: Font = .system(size: rowTitleBase)
    static let link: Font = .system(size: rowTitleBase)
    /// Chip / subtitle / overdue (“1d overdue”) — 14pt at Small.
    /// Prefer `View.dayruleMeta()` so Bold Text and text-size bump apply.
    static let meta: Font = .system(size: metaBase)
    static let helper: Font = .footnote
    static let error: Font = .footnote
    static let button: Font = .headline
    static let count: Font = .subheadline.monospacedDigit()
    static let tabLabel: Font = .caption2.weight(.medium)

    /// Tightened tracking for brand and page titles.
    static let titleTracking: CGFloat = -0.5

    /// List item titles: 16pt + bump for default sizes; body when the system
    /// accessibility text size is on. `dense` is kept for call-site clarity.
    static func rowTitle(
        dense: Bool,
        accessibilitySize: Bool = false,
        bump: CGFloat = 0
    ) -> Font {
        _ = dense
        if accessibilitySize { return Font.body }
        return Font.system(size: rowTitleBase + bump)
    }

    static func link(
        dense: Bool,
        accessibilitySize: Bool = false,
        bump: CGFloat = 0
    ) -> Font {
        rowTitle(dense: dense, accessibilitySize: accessibilitySize, bump: bump)
    }

    /// Meta / chip size; `bold` mirrors system Bold Text.
    static func meta(bold: Bool = false, bump: CGFloat = 0) -> Font {
        Font.system(size: metaBase + bump).weight(bold ? .bold : .regular)
    }

    /// Resolved weight when the caller passes an optional role weight and Bold Text is on.
    static func resolvedWeight(_ preferred: Font.Weight?, boldText: Bool) -> Font.Weight? {
        if boldText { return .bold }
        return preferred
    }
}

private struct DayruleRowTitleModifier: ViewModifier {
    @Environment(\.dayruleDenseLayout) private var dense
    @Environment(\.dayruleTextSizeBump) private var textBump
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.legibilityWeight) private var legibilityWeight
    var weight: Font.Weight?

    func body(content: Content) -> some View {
        let base = DayruleType.rowTitle(
            dense: dense,
            accessibilitySize: dynamicTypeSize.isAccessibilitySize,
            bump: textBump
        )
        let resolved = DayruleType.resolvedWeight(
            weight,
            boldText: legibilityWeight == .bold
        )
        content.font(resolved.map { base.weight($0) } ?? base)
    }
}

private struct DayruleLinkModifier: ViewModifier {
    @Environment(\.dayruleDenseLayout) private var dense
    @Environment(\.dayruleTextSizeBump) private var textBump
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.legibilityWeight) private var legibilityWeight

    func body(content: Content) -> some View {
        let base = DayruleType.link(
            dense: dense,
            accessibilitySize: dynamicTypeSize.isAccessibilitySize,
            bump: textBump
        )
        content.font(
            legibilityWeight == .bold ? base.weight(.bold) : base
        )
    }
}

private struct DayruleMetaModifier: ViewModifier {
    @Environment(\.dayruleTextSizeBump) private var textBump
    @Environment(\.legibilityWeight) private var legibilityWeight
    var weight: Font.Weight?

    func body(content: Content) -> some View {
        if legibilityWeight == .bold {
            content.font(DayruleType.meta(bold: true, bump: textBump))
        } else if let weight {
            content.font(Font.system(size: DayruleType.metaBase + textBump).weight(weight))
        } else {
            content.font(DayruleType.meta(bold: false, bump: textBump))
        }
    }
}

extension View {
    /// Row title that follows `dayruleDenseLayout` (16pt default / body at AX)
    /// and system Bold Text.
    func dayruleRowTitle(_ weight: Font.Weight? = nil) -> some View {
        modifier(DayruleRowTitleModifier(weight: weight))
    }

    func dayruleLink() -> some View {
        modifier(DayruleLinkModifier())
    }

    /// Meta / chip / overdue type (14pt) that follows system Bold Text.
    func dayruleMeta(_ weight: Font.Weight? = nil) -> some View {
        modifier(DayruleMetaModifier(weight: weight))
    }
}

/// Default `Text` / control font for dense chrome (Mac DayruleApp parity).
/// Accessibility Dynamic Type sizes keep the system body scale instead of 15pt.
/// Honours system Bold Text when pinning the dense size.
struct DayruleDenseBodyFont: ViewModifier {
    var dense: Bool
    @Environment(\.dayruleTextSizeBump) private var textBump
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.legibilityWeight) private var legibilityWeight

    func body(content: Content) -> some View {
        if dense, !dynamicTypeSize.isAccessibilitySize {
            let font = Font.system(size: DayruleType.denseBodyBase + textBump)
                .weight(legibilityWeight == .bold ? .bold : .regular)
            content.environment(\.font, font)
        } else {
            content
        }
    }
}
