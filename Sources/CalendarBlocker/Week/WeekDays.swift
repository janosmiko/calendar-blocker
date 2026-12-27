import SwiftUI

/// Seven days that scroll to the sides. The day titles and the hours stay in view.
struct WeekDays: View {
    static let hourHeightKey = "hourHeight"
    static let defaultHourHeight: CGFloat = 48
    private static let firstHour: CGFloat = 7
    private static let smallestHour = WeekSnap.hourHeights.first ?? defaultHourHeight
    private static let largestHour = WeekSnap.hourHeights.last ?? defaultHourHeight
    private static let gutter: CGFloat = 52
    private static let titleHeight: CGFloat = 36
    private static let allDayHeight: CGFloat = 24
    // shortcut: the scroll area ends two years before and after today, raise `weeksAround` if a user needs more.
    private static let weeksAround = 104
    private static let dayCount = (2 * weeksAround + 1) * 7

    let model: AppModel
    let now: Date
    private let dayWidth: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var origin: Date
    @State private var position = ScrollPosition()
    /// The day at the left edge.
    @State private var shownDay: Int
    /// The day that the app scrolls to. The days on the way there are not a choice of the user.
    @State private var targetDay: Int?
    @State private var hour = HourOffset()
    @State private var hourHeight: CGFloat

    init(model: AppModel, now: Date, width: CGFloat) {
        let origin = Self.startOfWeek(weeksFromNow: -Self.weeksAround)
        let day = Self.index(of: model.firstDay ?? now, from: origin)
        self.model = model
        self.now = now
        dayWidth = max((width - Self.gutter) / 7, 1)
        _origin = State(initialValue: origin)
        _shownDay = State(initialValue: day)
        _targetDay = State(initialValue: day)
        let saved = UserDefaults.standard.object(forKey: Self.hourHeightKey) as? Double ?? Self.defaultHourHeight
        _hourHeight = State(initialValue: min(max(saved, Self.smallestHour), Self.largestHour))
    }

    /// A class, so that a vertical scroll does not draw the view again.
    @MainActor private final class HourOffset {
        var y: CGFloat = 0
        var zoom: Zoom?
    }

    /// The sizes are without the header.
    private struct Zoom {
        let startHeight: CGFloat
        let pointer: CGFloat
        let viewHeight: CGFloat
    }

    private struct Place: Equatable {
        let day: Int
        let dayWidth: CGFloat
    }

    private struct Day: Identifiable {
        let id: Int
        let date: Date
        let layout: DayLayout
    }

    private var firstDay: Int { Self.index(of: model.firstDay ?? now, from: origin) }

    private var days: [Day] {
        let loaded = max(firstDay - AppModel.loadedDays, 0)..<min(firstDay + 7 + AppModel.loadedDays, Self.dayCount)
        return loaded.compactMap { index in
            date(index).map { Day(id: index, date: $0, layout: DayLayout(day: $0, items: model.weekItems)) }
        }
    }

    var body: some View {
        let days = days
        let headerHeight = headerHeight(of: days)
        ScrollView([.horizontal, .vertical]) { content(days, headerHeight: headerHeight) }
            .scrollPosition($position)
            .scrollTargetBehavior(WeekSnap(dayWidth: dayWidth, hourHeight: hourHeight))
            .scrollIndicators(.never)
            .background {
                ZoomArea {
                    zoom(by: $0, at: $1 - headerHeight, viewHeight: $2 - headerHeight)
                } end: {
                    endZoom()
                }
            }
            .onScrollGeometryChange(for: Place.self) {
                Place(day: Int(($0.contentOffset.x / dayWidth).rounded()), dayWidth: dayWidth)
            } action: { old, new in
                // After a size change, the old offset points to another day.
                if old.dayWidth == new.dayWidth { show(new.day) }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { hour.y = $1 }
            .onScrollPhaseChange { _, phase in
                if phase == .tracking || phase == .interacting { targetDay = nil }
            }
            // SwiftUI ignores a scroll before the first layout.
            .task {
                hour.y = Self.firstHour * hourHeight
                scroll(to: firstDay, animated: false)
            }
            .onChange(of: dayWidth) { scroll(to: firstDay, animated: false) }
            .onChange(of: firstDay) {
                if firstDay != shownDay { scroll(to: firstDay, animated: !reducesMotion) }
            }
    }

    private static func index(of day: Date, from origin: Date) -> Int {
        let index = Calendar.current.dateComponents([.day], from: origin, to: day).day ?? 0
        return min(max(index, 0), dayCount - 7)
    }

    private static func startOfWeek(weeksFromNow weeks: Int) -> Date {
        let calendar = Calendar.current
        let week = calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? calendar.startOfDay(for: .now)
        return calendar.date(byAdding: .day, value: 7 * weeks, to: week) ?? week
    }

    private func date(_ index: Int) -> Date? { Calendar.current.date(byAdding: .day, value: index, to: origin) }

    private func scroll(to day: Int, animated: Bool) {
        targetDay = day
        // The days between two far weeks are not loaded.
        let isNear = abs(day - shownDay) <= AppModel.loadedDays
        withAnimation(animated && isNear ? Motion.slide : nil) {
            position.scrollTo(point: CGPoint(x: CGFloat(day) * dayWidth, y: hour.y))
        }
    }

    private func zoom(by factor: CGFloat, at y: CGFloat, viewHeight: CGFloat) {
        let zoom = Zoom(startHeight: hour.zoom?.startHeight ?? hourHeight, pointer: max(y, 0), viewHeight: viewHeight)
        hour.zoom = zoom
        setHourHeight(hourHeight * factor, zoom: zoom)
    }

    private func endZoom() {
        guard let zoom = hour.zoom else { return }
        hour.zoom = nil
        withAnimation(reducesMotion ? nil : Motion.quick) {
            setHourHeight(WeekSnap.level(of: hourHeight, from: zoom.startHeight), zoom: zoom, snaps: true)
        }
    }

    /// The time under the pointer stays at its place. A snap moves it to put the start of an hour at the top.
    private func setHourHeight(_ height: CGFloat, zoom: Zoom, snaps: Bool = false) {
        // A smaller day than the window leaves an empty area.
        let smallest = min(max(Self.smallestHour, zoom.viewHeight / 24), hourHeight)
        let new = min(max(height, smallest), Self.largestHour)
        guard new != hourHeight || snaps else { return }
        var top = (hour.y + zoom.pointer) * new / hourHeight - zoom.pointer
        if snaps {
            let step = WeekSnap.timeStep(new)
            top = (top / step).rounded() * step
        }
        hourHeight = new
        hour.y = min(max(top, 0), max(24 * new - zoom.viewHeight, 0))
        UserDefaults.standard.set(Double(new), forKey: Self.hourHeightKey)
        position.scrollTo(point: CGPoint(x: CGFloat(targetDay ?? shownDay) * dayWidth, y: hour.y))
    }

    private func show(_ day: Int) {
        shownDay = day
        if let targetDay {
            if day == targetDay { self.targetDay = nil }
            return
        }
        Task {
            // The first layout reports day 0 for a moment.
            guard day == shownDay, day != firstDay, let date = date(day) else { return }
            await model.scrolled(to: date)
        }
    }

    private func headerHeight(of days: [Day]) -> CGFloat {
        let first = firstDay
        let allDayRows = days.filter { (first..<first + 7).contains($0.id) }.map(\.layout.allDay.count).max() ?? 0
        return Self.titleHeight + CGFloat(allDayRows) * Self.allDayHeight
    }

    private func content(_ days: [Day], headerHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: headerHeight)
            row(days) { WeekDayColumn(model: model, day: $0.date, blocks: $0.layout.blocks, now: now, hourHeight: hourHeight) }
                .frame(height: 24 * hourHeight)
        }
        .overlay(alignment: .topLeading) { hours.padding(.top, headerHeight).pinned(.horizontal) }
        .overlay(alignment: .top) {
            row(days) { title($0) }
                .frame(height: headerHeight, alignment: .top)
                .clipped()
                .background(.background)
                .overlay(alignment: .bottom) { Divider() }
                .pinned(.vertical)
        }
        .overlay(alignment: .topLeading) {
            Rectangle().fill(.background)
                .frame(width: Self.gutter, height: headerHeight)
                .overlay(alignment: .bottom) { Divider() }
                .pinned([.horizontal, .vertical])
        }
        .animation(reducesMotion ? nil : Motion.quick, value: headerHeight)
    }

    /// Only the loaded days have a view. The space before them keeps each day at its place.
    private func row(_ days: [Day], @ViewBuilder day: @escaping (Day) -> some View) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: Self.gutter + CGFloat(days.first?.id ?? 0) * dayWidth, height: 1)
            ForEach(days) { day($0).frame(width: dayWidth) }
        }
        .frame(width: Self.gutter + CGFloat(Self.dayCount) * dayWidth, alignment: .leading)
    }

    private func title(_ day: Day) -> some View {
        VStack(spacing: 4) {
            DayTitle(day: day.date, isToday: Calendar.current.isDate(day.date, inSameDayAs: now))
            ForEach(day.layout.allDay) { item in
                WeekEventView(model: model, item: item, height: 20, isPast: item.event.end < now)
                    .frame(height: 20)
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 6)
    }

    private var hours: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text("\(hour):00")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 4)
                    .frame(width: Self.gutter, height: hourHeight, alignment: .topTrailing)
            }
        }
        .background(.background)
        .accessibilityHidden(true)
    }
}

private extension View {
    /// Keeps the view at the edge of the scroll view.
    func pinned(_ axes: Axis.Set) -> some View {
        visualEffect { content, proxy in
            let place = proxy.frame(in: .scrollView)
            return content.offset(x: axes.contains(.horizontal) ? -place.minX : 0,
                                  y: axes.contains(.vertical) ? -place.minY : 0)
        }
    }
}
