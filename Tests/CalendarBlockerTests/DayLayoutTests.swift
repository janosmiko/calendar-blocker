import Foundation
import Testing
@testable import CalendarBlocker

struct DayLayoutTests {
    let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))

    private func item(_ id: String, _ from: Double, _ to: Double, allDay: Bool = false) -> EventItem {
        EventItem(event: EventSnapshot(localID: id, externalID: id, calendarID: "c", title: id,
                                       start: day.addingTimeInterval(from * 3600), end: day.addingTimeInterval(to * 3600),
                                       isAllDay: allDay), modes: [:])
    }

    private func layout(_ items: EventItem...) -> DayLayout { DayLayout(day: day, items: items) }

    @Test func overlappingEventsShareTheWidth() {
        let blocks = layout(item("a", 9, 11), item("b", 10, 12), item("c", 11, 13), item("d", 14, 15)).blocks
        #expect(blocks.map(\.item.event.localID) == ["a", "b", "c", "d"])
        #expect(blocks.map(\.column) == [0, 1, 0, 0])
        #expect(blocks.map(\.columns) == [2, 2, 2, 1])
    }

    @Test func eventsThatTouchDoNotOverlap() {
        #expect(layout(item("a", 9, 10), item("b", 10, 11)).blocks.map(\.columns) == [1, 1])
    }

    @Test func eventAcrossMidnightIsCutAtBothDays() {
        let night = item("n", 23, 25)
        #expect(layout(night).blocks.map { [$0.startMinute, $0.endMinute] } == [[1380, 1440]])
        let next = DayLayout(day: day.addingTimeInterval(86_400), items: [night])
        #expect(next.blocks.map { [$0.startMinute, $0.endMinute] } == [[0, 60]])
    }

    @Test func allDayAndLongEventsGoToTheTopRow() {
        let result = layout(item("a", 0, 24, allDay: true), item("trip", -10, 40), item("m", 9, 10))
        #expect(result.allDay.map(\.event.localID) == ["a", "trip"])
        #expect(result.blocks.map(\.item.event.localID) == ["m"])
        #expect(DayLayout(day: day.addingTimeInterval(86_400), items: [item("a", 0, 24, allDay: true)]).allDay.isEmpty)
    }

    @Test func shortEventNearMidnightStaysInsideTheDay() {
        #expect(layout(item("s", 23.9, 23.95)).blocks.map { [$0.startMinute, $0.endMinute] } == [[1410, 1440]])
    }
}
