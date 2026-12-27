import SwiftUI

enum Highlight: CaseIterable {
    case noCopies, someMissing

    static let key = "highlightsNotBlocked"

    /// Past, declined, and all-day events need no copies, so they get no highlight.
    init?(_ item: EventItem, in overview: Overview, now: Date = .now) {
        let targets = overview.targets(for: item.event.calendarID)
        guard !item.event.isDeclined, !item.event.isAllDay, item.event.end > now,
              targets.contains(where: { item.modes[$0.id] == nil })
        else { return nil }
        self = item.modes.isEmpty ? .noCopies : .someMissing
    }

    var title: String { self == .noCopies ? "Not blocked" : "Partly blocked" }
    var symbol: String { self == .noCopies ? "exclamationmark.circle.fill" : "exclamationmark.circle" }
}

struct HighlightButton: View {
    @AppStorage(Highlight.key) private var isOn = false

    var body: some View {
        Toggle("Highlight", systemImage: isOn ? "exclamationmark.circle.fill" : "exclamationmark.circle", isOn: $isOn)
            .toggleStyle(.button)
            .help("Highlight events that are not blocked in every calendar")
    }
}

/// Black or white and not red, because red can be the color of a calendar.
struct HighlightMark: View {
    let highlight: Highlight

    var body: some View {
        Image(systemName: highlight.symbol).symbolRenderingMode(.monochrome).foregroundStyle(.primary).accessibilityLabel(highlight.title)
    }
}

struct HighlightBadge: View {
    let highlight: Highlight

    var body: some View {
        Text(highlight.title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(highlight == .noCopies ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background {
                if highlight == .noCopies { Capsule().fill(.primary) } else { Capsule().strokeBorder(.secondary) }
            }
            .fixedSize()
    }
}
