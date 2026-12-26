import Foundation

protocol CalendarGateway: Sendable {
    func calendars() -> [CalendarInfo]
    func events(in calendarIDs: Set<String>, from: Date, to: Date) -> [EventSnapshot]
    func event(localID: String) -> EventSnapshot?
    func create(_ content: CopyContent, in calendarID: String) throws -> EventSnapshot
    func update(localID: String, in calendarID: String, to content: CopyContent) throws -> EventSnapshot
    func delete(localID: String, in calendarID: String) throws
    func reply(_ reply: Reply, to event: EventSnapshot, wholeSeries: Bool) throws
}

enum GatewayError: LocalizedError {
    case calendarUnavailable
    case notACopy
    case copyNotFound
    case replyNotPossible
    case replyNotSaved

    var errorDescription: String? {
        switch self {
        case .calendarUnavailable: "The calendar is missing or read-only."
        case .notACopy: "The event has guests or repeats, so it is not a copy. The app did not change it."
        case .copyNotFound: "The copy is not in the calendar at the moment. Try again in 10 minutes."
        case .replyNotPossible: "The app cannot reply to this event. Reply in Apple Calendar."
        case .replyNotSaved: "macOS did not save the reply. Reply in Apple Calendar."
        }
    }
}
