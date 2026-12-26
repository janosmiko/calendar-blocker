import SwiftUI

struct WeekView: View {
    static let hourHeight: CGFloat = 48
    static let gutter: CGFloat = 52

    let model: AppModel
    @AppStorage(Highlight.key) private var highlights = false
    @State private var position = ScrollPosition(y: 7 * hourHeight)

    private var days: [Date] {
        guard let start = model.weekStart else { return [] }
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        let layouts = days.map { (day: $0, layout: DayLayout(day: $0, items: model.weekItems)) }
        VStack(spacing: 0) {
            toolbar
            legend
            ProblemsView(problems: model.problems)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                    Section {
                        grid(layouts.map(\.layout))
                    } header: {
                        header(layouts)
                    }
                }
            }
            .scrollPosition($position)
        }
        .frame(minWidth: 800, minHeight: 480)
        .task { await model.showWeek(containing: model.weekRequest ?? .now) }
        .onDisappear { model.closeWeek() }
    }

    private var toolbar: some View {
        HStack {
            if let first = days.first, let last = days.last {
                Text((first..<last).formatted(.interval.day().month(.wide).year())).font(.title2.bold())
            }
            Spacer()
            InboxButton(model: model).labelStyle(.titleAndIcon)
            HighlightButton().labelStyle(.titleAndIcon)
            Button("Previous week", systemImage: "chevron.left") { Task { await model.moveWeek(by: -1) } }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Today") { Task { await model.showWeek(containing: .now) } }
                .labelStyle(.titleOnly)
                .keyboardShortcut("t", modifiers: .command)
            Button("Next week", systemImage: "chevron.right") { Task { await model.moveWeek(by: 1) } }
                .keyboardShortcut(.rightArrow, modifiers: .command)
        }
        .labelStyle(.iconOnly)
        .padding([.horizontal, .top], 12)
    }

    private var legend: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 14) {
                ForEach(model.overview.visibleCalendars) { calendar in
                    Label { Text(calendar.title) } icon: {
                        Image(systemName: "circle.fill").foregroundStyle(calendar.color).imageScale(.small)
                    }
                }
                Label("Busy copy", systemImage: CopyMode.busy.symbol).foregroundStyle(.secondary)
                Label("Details copy", systemImage: CopyMode.details.symbol).foregroundStyle(.secondary)
                if highlights {
                    ForEach(Highlight.allCases, id: \.self) {
                        Label($0.title, systemImage: $0.symbol).foregroundStyle(.red)
                    }
                }
            }
            .font(.callout)
            .padding(12)
        }
        .scrollIndicators(.never)
    }

    private func header(_ layouts: [(day: Date, layout: DayLayout)]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: Self.gutter, height: 1)
            ForEach(layouts, id: \.day) { day, layout in
                VStack(spacing: 2) {
                    Text(day, format: .dateTime.weekday(.abbreviated).day())
                        .font(.headline)
                        .foregroundStyle(Calendar.current.isDateInToday(day) ? Color.accentColor : .primary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(layout.allDay) { WeekEventView(model: model, item: $0, height: 20).frame(height: 20) }
                }
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
        .background(.background)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func grid(_ layouts: [DayLayout]) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { hour in
                    HStack(alignment: .top, spacing: 4) {
                        Text("\(hour):00")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: Self.gutter - 4, alignment: .trailing)
                        VStack { Divider() }
                    }
                    .frame(height: Self.hourHeight, alignment: .top)
                }
            }
            .accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(layouts.indices, id: \.self) { WeekDayColumn(model: model, blocks: layouts[$0].blocks) }
            }
            .padding(.leading, Self.gutter)
        }
        .frame(height: 24 * Self.hourHeight)
    }
}
