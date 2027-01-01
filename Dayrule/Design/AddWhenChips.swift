import SwiftUI

/// Capture When for the paper Add bar — Today / Tomorrow / Backlog / Not now
/// without opening the When sheet (PLAN faster capture + When).
enum AddWhenChoice: String, CaseIterable, Identifiable, Sendable {
    case today
    case tomorrow
    case backlog
    case notNow

    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .backlog: "Backlog"
        case .notNow: "Not now"
        }
    }

    func tint(_ colors: DayruleColors) -> Color {
        switch self {
        case .today: colors.today
        case .tomorrow: colors.scheduled
        case .backlog: colors.ready
        case .notNow: colors.later
        }
    }

    func commandsWhen(today: LocalDate) -> Commands.When {
        switch self {
        case .today: .today
        case .tomorrow: .date(When.addLocalDays(today, 1))
        case .backlog: .ready
        case .notNow: .later
        }
    }
}

/// Quiet paper chips under the Add field while it’s focused.
struct AddWhenChips: View {
    var colors: DayruleColors
    var selected: AddWhenChoice?
    var submitsImmediately: Bool = false
    var onSelect: (AddWhenChoice) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Tokens.Space.s) {
                ForEach(AddWhenChoice.allCases) { choice in
                    chip(choice)
                }
            }
            .padding(.vertical, Tokens.Space.xs)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("When")
    }

    private func chip(_ choice: AddWhenChoice) -> some View {
        let isSelected = selected == choice
        let tint = choice.tint(colors)
        return Button {
            onSelect(choice)
        } label: {
            HStack(spacing: Tokens.Space.xs) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                Text(choice.label)
                    .font(DayruleType.meta)
            }
            .foregroundStyle(isSelected ? colors.bg : tint)
            .padding(.horizontal, Tokens.Space.m)
            .padding(.vertical, Tokens.Space.xs)
            .background(
                RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous)
                    .fill(isSelected ? tint : colors.sidebarWash)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Tokens.radiusCard, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? tint
                            : colors.hairline,
                        lineWidth: colors.increasedContrast ? 1.5 : 1
                    )
            )
            #if os(iOS)
            .frame(minHeight: Tokens.minHit)
            #endif
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(choice.label)
        .accessibilityHint(submitsImmediately ? "Adds this to-do for \(choice.label)" : "")
        .accessibilityIdentifier("list.addWhen.\(choice.rawValue)")
    }
}
