import SwiftUI

struct EventRow: View {
    let model: AppModel
    let item: EventItem
    let isExpanded: Bool
    /// An event in the inbox stands for its whole series.
    var isInInbox = false
    let toggle: () -> Void
    @AppStorage(Highlight.key) private var highlights = false

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var event: EventSnapshot { item.event }
    private var calendar: CalendarInfo? { model.overview.calendars.first { $0.id == event.calendarID } }
    private var highlight: Highlight? { highlights ? Highlight(item, in: model.overview) : nil }
    private var preset: [String: CopyMode]? { model.overview.presets[event.calendarID] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(action: toggle) { summary }
                    .buttonStyle(.plain)
                    .accessibilityHint(isExpanded ? "Hides the target calendars" : "Shows the target calendars")
                if let preset, preset != item.modes {
                    Button("Apply preset") {
                        if isInInbox, event.occurrence != nil {
                            model.applyPresetToSeries(of: event)
                        } else {
                            model.applyPreset(to: event)
                        }
                    }
                }
                if isInInbox {
                    Button("Ignore") { model.ignore(event) }.help("Remove from the inbox without a copy")
                }
            }
            if isExpanded { TargetsView(model: model, item: item, wholeSeries: isInInbox && event.occurrence != nil).padding(.leading, 20).transition(.opacity) }
        }
        .padding(8)
        .background(.quaternary.opacity(isExpanded ? 0.6 : isHovered ? 0.35 : 0), in: .rect(cornerRadius: 8))
        // No event in the inbox has a copy, so a border there would mark every row.
        .highlightBorder(isInInbox ? nil : highlight, cornerRadius: 8)
        .animation(Motion.quick, value: isHovered)
        .onHover { isHovered = $0 }
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: "circle.fill")
                .foregroundStyle(calendar?.color ?? .gray)
                .imageScale(.small)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(event.title.isEmpty ? "No title" : event.title).lineLimit(1)
                Text("\(event.timeText) · \(calendar?.title ?? "")").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            ZStack {
                if let highlight {
                    HighlightBadge(highlight: highlight).id(highlight).transition(Motion.pop(reduced: reducesMotion))
                }
            }
            .animation(Motion.quick, value: highlight)
            let copies = model.overview.copies(of: item)
            CopyIcons(copies: copies)
                .help(copies.places.joined(separator: ", "))
                .accessibilityElement()
                .accessibilityLabel(copies.places.joined(separator: ", "))
                .accessibilityHidden(copies.isEmpty)
        }
        .contentShape(.rect)
    }
}
