import SwiftUI

extension CopyMode {
    var symbol: String { self == .details ? "doc.text.fill" : "lock.fill" }
}

struct WeekEventView: View {
    let model: AppModel
    let item: EventItem
    let height: CGFloat
    @State private var isOpen = false
    @AppStorage(Highlight.key) private var highlights = false

    private var event: EventSnapshot { item.event }
    private var highlight: Highlight? { highlights ? Highlight(item, in: model.overview) : nil }
    private var source: CalendarInfo? { model.overview.calendars.first { $0.id == event.calendarID } }
    private var color: Color { source?.color ?? .gray }
    /// Hidden calendars stay in the list, because a copy in a hidden calendar still exists.
    private var copies: [(calendar: CalendarInfo, mode: CopyMode)] {
        model.overview.calendars.compactMap { calendar in item.modes[calendar.id].map { (calendar, $0) } }
    }

    private var summary: String {
        let places = copies.map { "\($0.mode == .details ? "Details" : "Busy") in \($0.calendar.title)" }
        return ([event.titleText, event.timeText, source?.title ?? ""] + (places.isEmpty ? ["Not copied"] : places)
            + (highlight == .someMissing ? [Highlight.someMissing.title] : []))
            .joined(separator: ", ")
    }

    var body: some View {
        Button { isOpen = true } label: { label }
            .buttonStyle(.plain)
            .help(summary)
            .accessibilityLabel(summary)
            .popover(isPresented: $isOpen, arrowEdge: .trailing) { details }
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Text(event.titleText).lineLimit(1)
                Spacer(minLength: 0)
                if height < 36 { markers }
            }
            if height >= 36 {
                Text(event.timeText).foregroundStyle(.secondary).lineLimit(1)
                markers
            }
        }
        .font(.caption)
        .padding(.leading, 7)
        .padding(.trailing, 3)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(color.opacity(0.18))
        .overlay(alignment: .leading) { color.frame(width: 3) }
        .clipShape(.rect(cornerRadius: 4))
        .highlightBorder(highlight, cornerRadius: 4)
        .contentShape(.rect)
    }

    private var markers: some View {
        HStack(spacing: 3) {
            if let highlight { HighlightMark(highlight: highlight) }
            ForEach(copies, id: \.calendar.id) { copy in
                Image(systemName: copy.mode.symbol).foregroundStyle(copy.calendar.color)
            }
        }
        .imageScale(.small)
        .layoutPriority(1)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(event.titleText).font(.headline)
            Text("\(event.timeText) · \(source?.title ?? "")").foregroundStyle(.secondary)
            if let location = event.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse").lineLimit(2)
            }
            if let preset = model.overview.presets[event.calendarID], preset != item.modes {
                Button("Apply preset") { model.applyPreset(to: event) }
            }
            Divider()
            TargetsView(model: model, item: item)
        }
        .padding()
        .frame(width: 420)
    }
}
