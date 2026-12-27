import SwiftUI

struct WeekView: View {
    let model: AppModel
    @AppStorage(Highlight.key) private var highlights = false

    private var days: [Date] {
        guard let start = model.firstDay else { return [] }
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            legend
            ProblemsView(problems: model.problems)
            Divider()
            GeometryReader { proxy in
                if model.firstDay != nil {
                    TimelineView(.everyMinute) { WeekDays(model: model, now: $0.date, width: proxy.size.width) }
                }
            }
        }
        .frame(minWidth: 800, minHeight: 480)
        .ignoresSafeArea(edges: .top)
        .themed()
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
            Button("Previous week", systemImage: "chevron.left") { move(by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Today") { showToday() }
                .labelStyle(.titleOnly)
                .keyboardShortcut("t", modifiers: .command)
            Button("Next week", systemImage: "chevron.right") { move(by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
        }
        .labelStyle(.iconOnly)
        .padding(.top, 4)
        .padding(.trailing, 12)
        // The close, minimize and zoom buttons are here.
        .padding(.leading, 80)
        .background { Color.clear.contentShape(.rect).gesture(WindowDragGesture()) }
    }

    private func move(by weeks: Int) {
        Task { await model.moveWeek(by: weeks) }
    }

    private func showToday() {
        Task { await model.showWeek(containing: .now) }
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
                        Label($0.title, systemImage: $0.symbol).foregroundStyle(.primary)
                    }
                }
            }
            .font(.callout)
            .padding(12)
        }
        .scrollIndicators(.never)
    }
}
