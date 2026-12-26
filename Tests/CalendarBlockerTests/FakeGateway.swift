import Foundation
@testable import CalendarBlocker

/// Tests use it from one task at a time.
final class FakeGateway: CalendarGateway, @unchecked Sendable {
    var calendarList = ["work1", "work2", "work3", "work4", "personal1"].map {
        CalendarInfo(id: $0, title: $0, account: "Test")
    }
    var stored: [EventSnapshot] = []
    var updates = 0
    var failsWrites = false
    var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var nextID = 1

    func calendars() -> [CalendarInfo] { calendarList }

    func events(in calendarIDs: Set<String>, from: Date, to: Date) -> [EventSnapshot] {
        stored.filter { calendarIDs.contains($0.calendarID) && $0.end > from && $0.start < to }
    }

    func event(localID: String) -> EventSnapshot? { stored.first { $0.localID == localID } }

    func create(_ content: CopyContent, in calendarID: String) throws -> EventSnapshot {
        if failsWrites { throw GatewayError.calendarUnavailable }
        let id = "copy\(nextID)"
        nextID += 1
        let event = EventSnapshot(localID: id, externalID: "ext-\(id)", calendarID: calendarID,
                                  title: "", start: content.start, end: content.end)
        stored.append(Self.fill(event, content))
        return stored[stored.count - 1]
    }

    func update(localID: String, in calendarID: String, to content: CopyContent) throws -> EventSnapshot {
        if failsWrites { throw GatewayError.calendarUnavailable }
        guard let index = stored.firstIndex(where: { $0.localID == localID && $0.calendarID == calendarID })
        else { throw GatewayError.calendarUnavailable }
        updates += 1
        stored[index] = Self.fill(stored[index], content)
        return stored[index]
    }

    func delete(localID: String, in calendarID: String) throws {
        if failsWrites { throw GatewayError.calendarUnavailable }
        stored.removeAll { $0.localID == localID && $0.calendarID == calendarID }
    }

    func reply(_ reply: Reply, to event: EventSnapshot, wholeSeries: Bool) throws {
        if failsWrites { throw GatewayError.replyNotSaved }
        for index in stored.indices where stored[index].calendarID == event.calendarID
            && stored[index].seriesID == event.seriesID && (wholeSeries || stored[index].occurrence == event.occurrence) {
            stored[index].reply = reply
        }
    }

    func edit(_ localID: String, _ change: (inout EventSnapshot) -> Void) {
        guard let index = stored.firstIndex(where: { $0.localID == localID }) else { return }
        change(&stored[index])
    }

    func only(in calendarID: String) -> EventSnapshot? {
        let events = stored.filter { $0.calendarID == calendarID }
        return events.count == 1 ? events[0] : nil
    }

    private static func fill(_ event: EventSnapshot, _ content: CopyContent) -> EventSnapshot {
        var event = event
        event.title = content.title
        event.start = content.start
        event.end = content.end
        event.isAllDay = content.isAllDay
        event.location = content.location
        event.notes = content.notes
        event.url = content.url
        event.isFree = content.isFree
        return event
    }
}
