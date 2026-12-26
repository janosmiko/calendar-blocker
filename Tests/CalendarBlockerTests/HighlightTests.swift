import Foundation
import Testing
@testable import CalendarBlocker

struct HighlightTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let overview = Overview(calendars: ["work4", "work1", "work2", "hidden", "readonly"].map {
        CalendarInfo(id: $0, title: $0, account: "Test", isWritable: $0 != "readonly")
    }, hiddenCalendarIDs: ["hidden"])

    private func result(_ modes: [String: CopyMode], startsIn offset: TimeInterval = 3600, declined: Bool = false, allDay: Bool = false) -> Highlight? {
        let start = now + offset
        let event = EventSnapshot(localID: "e", externalID: "e", calendarID: "work4", title: "Event",
                                  start: start, end: start + 1800, isAllDay: allDay, reply: declined ? .declined : nil)
        return Highlight(EventItem(event: event, modes: modes), in: overview, now: now)
    }

    @Test func marksEventsByTheirMissingCopies() {
        #expect(result([:]) == .noCopies)
        #expect(result(["work1": .busy]) == .someMissing)
        #expect(result(["work1": .busy, "work2": .details]) == nil)
    }

    @Test func ignoresPastDeclinedAndAllDayEvents() {
        #expect(result([:], startsIn: -7200) == nil)
        #expect(result([:], declined: true) == nil)
        #expect(result([:], allDay: true) == nil)
    }

    @Test func ignoresEventsWithoutATarget() {
        let event = EventSnapshot(localID: "e", externalID: "e", calendarID: "only", title: "Event", start: now + 60, end: now + 120)
        let alone = Overview(calendars: [CalendarInfo(id: "only", title: "only", account: "Test")])
        #expect(Highlight(EventItem(event: event, modes: [:]), in: alone, now: now) == nil)
    }
}
