import SwiftUI

/// Read-only calendar overlay row (web `CalendarEventRows`). Leading slot
/// matches the to-do checkbox column so titles line up.
struct CalendarEventRow: View {
    var event: CalendarEvent

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ScaledMetric(relativeTo: .body) private var leadingSlot: CGFloat = Tokens.rowLeadingSlot

    var body: some View {
        let colors = DayruleColors.resolve(
            colorScheme: colorScheme,
            contrast: colorSchemeContrast,
            reduceTransparency: reduceTransparency
        )
        RuledRow {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.rowGlyphSpacing) {
                Text("·")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: leadingSlot, alignment: .center)
                    .accessibilityHidden(true)
                Text(event.title)
                    .dayruleRowTitle()
                    .foregroundStyle(colors.text)
                    .lineLimit(1)
                Spacer(minLength: Tokens.Space.s)
                Text(event.time ?? "all day")
                    .dayruleMeta()
                    .foregroundStyle(colors.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier("calendar.event.\(event.uid)")
    }

    private var accessibilityLabel: String {
        if let time = event.time {
            return "\(event.title), \(time), calendar"
        }
        return "\(event.title), all day, calendar"
    }
}
