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

    var title: String { self == .noCopies ? "Not blocked" : "Not blocked everywhere" }
    var symbol: String { self == .noCopies ? "exclamationmark.circle.fill" : "exclamationmark.circle" }
    var border: StrokeStyle { StrokeStyle(lineWidth: 2, dash: self == .noCopies ? [] : [5, 3]) }
}

struct HighlightButton: View {
    @AppStorage(Highlight.key) private var isOn = false

    var body: some View {
        Toggle("Highlight", systemImage: "exclamationmark.circle", isOn: $isOn)
            .toggleStyle(.button)
            .help("Highlight events that are not blocked in every calendar")
    }
}

struct HighlightMark: View {
    let highlight: Highlight

    var body: some View {
        Image(systemName: highlight.symbol).foregroundStyle(.red).accessibilityLabel(highlight.title)
    }
}

extension View {
    func highlightBorder(_ highlight: Highlight?, cornerRadius: CGFloat) -> some View {
        overlay {
            if let highlight {
                RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.red, style: highlight.border)
            }
        }
    }
}
