import AppKit
import EventKit

/// Unchecked: EKEventStore is not Sendable, but EventKit allows use from any thread.
final class EventKitGateway: CalendarGateway, @unchecked Sendable {
    private let store = EKEventStore()

    func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    func calendars() -> [CalendarInfo] {
        store.calendars(for: .event).map { calendar in
            let color = calendar.color?.usingColorSpace(.sRGB)
            return CalendarInfo(
                id: calendar.calendarIdentifier, title: calendar.title, account: calendar.source?.title ?? "",
                red: Double(color?.redComponent ?? 0.5), green: Double(color?.greenComponent ?? 0.5), blue: Double(color?.blueComponent ?? 0.5),
                isWritable: calendar.allowsContentModifications && !calendar.isSubscribed)
        }
        .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    func events(in calendarIDs: Set<String>, from: Date, to: Date) -> [EventSnapshot] {
        let calendars = store.calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        // EventKit searches every calendar when the list is empty.
        guard !calendars.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: calendars))
            .map(Self.snapshot)
    }

    func event(localID: String) -> EventSnapshot? {
        store.event(withIdentifier: localID).map(Self.snapshot)
    }

    func create(_ content: CopyContent, in calendarID: String) throws -> EventSnapshot {
        guard let calendar = store.calendar(withIdentifier: calendarID), calendar.allowsContentModifications
        else { throw GatewayError.calendarUnavailable }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        return try save(event, content)
    }

    func update(localID: String, in calendarID: String, to content: CopyContent) throws -> EventSnapshot {
        try save(copy(localID, calendarID), content)
    }

    func delete(localID: String, in calendarID: String) throws {
        try store.remove(copy(localID, calendarID), span: .thisEvent, commit: true)
    }

    /// The last check before a write. Copies never have guests and never repeat.
    private func copy(_ localID: String, _ calendarID: String) throws -> EKEvent {
        guard let event = store.event(withIdentifier: localID), event.calendar?.calendarIdentifier == calendarID
        else { throw GatewayError.calendarUnavailable }
        guard !event.hasAttendees, !event.hasRecurrenceRules, !event.isDetached else { throw GatewayError.notACopy }
        return event
    }

    private func save(_ event: EKEvent, _ content: CopyContent) throws -> EventSnapshot {
        event.title = content.title
        event.isAllDay = content.isAllDay
        event.timeZone = content.timeZoneID.flatMap(TimeZone.init(identifier:))
        event.startDate = content.start
        event.endDate = content.end
        event.location = content.location
        event.notes = content.notes
        event.url = content.url
        event.alarms = nil
        let availability: EKEventAvailability = content.isFree ? .free : .busy
        let needed: EKCalendarEventAvailabilityMask = content.isFree ? .free : .busy
        if event.calendar.supportedEventAvailabilities.contains(needed) { event.availability = availability }
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            event.reset()
            throw error
        }
        return Self.snapshot(event)
    }

    // MARK: Replies

    /// EventKit has no public way to reply, so this uses the internal property that holds the reply of the user.
    /// The checks turn the feature off if a macOS update removes the property.
    private static let replyKey = "participationStatus"
    private static let replyAllowedKey = "allowsParticipationStatusModifications"

    func reply(_ reply: Reply, to event: EventSnapshot, wholeSeries: Bool) throws {
        let target = try wholeSeries ? firstOccurrence(of: event) : occurrence(event)
        guard Self.canReply(to: target) else { throw GatewayError.replyNotPossible }
        let status = Self.status(of: reply).rawValue
        target.setValue(status, forKey: Self.replyKey)
        do {
            try store.save(target, span: wholeSeries ? .futureEvents : .thisEvent, commit: true)
        } catch {
            target.reset()
            throw error
        }
        guard target.value(forKey: Self.replyKey) as? Int == status else { throw GatewayError.replyNotSaved }
    }

    /// A lookup by ID returns the first occurrence of a series, so an occurrence needs a search by date.
    private func occurrence(_ event: EventSnapshot) throws -> EKEvent {
        guard let calendar = store.calendar(withIdentifier: event.calendarID) else { throw GatewayError.calendarUnavailable }
        let ref = EventRef(event)
        let found = store.events(matching: store.predicateForEvents(
            withStart: event.start.addingTimeInterval(-60), end: event.end.addingTimeInterval(60), calendars: [calendar]))
            .filter { ref.isExactly(Self.snapshot($0)) }
        guard found.count == 1 else { throw GatewayError.replyNotPossible }
        return found[0]
    }

    /// A change to "future events" from a later occurrence would split the series in two.
    private func firstOccurrence(of event: EventSnapshot) throws -> EKEvent {
        guard let first = store.event(withIdentifier: event.localID), first.hasRecurrenceRules, !first.isDetached,
              first.calendar?.calendarIdentifier == event.calendarID, let date = event.occurrence,
              first.occurrenceDate <= date, Self.snapshot(first).seriesID == event.seriesID
        else { throw GatewayError.replyNotPossible }
        return first
    }

    private static func isInvitation(_ event: EKEvent) -> Bool {
        event.attendees?.contains(where: \.isCurrentUser) == true && event.organizer?.isCurrentUser != true
    }

    private static func canReply(to event: EKEvent) -> Bool {
        guard isInvitation(event), event.calendar?.allowsContentModifications == true,
              event.responds(to: NSSelectorFromString("setParticipationStatus:")),
              event.responds(to: NSSelectorFromString(replyKey)),
              event.responds(to: NSSelectorFromString(replyAllowedKey))
        else { return false }
        return event.value(forKey: replyAllowedKey) as? Bool == true
    }

    private static func reply(of event: EKEvent) -> Reply? {
        let status = event.attendees?.first(where: \.isCurrentUser)?.participantStatus
        return Reply.allCases.first { Self.status(of: $0) == status }
    }

    private static func status(of reply: Reply) -> EKParticipantStatus {
        switch reply {
        case .accepted: .accepted
        case .tentative: .tentative
        case .declined: .declined
        }
    }

    private static func snapshot(_ event: EKEvent) -> EventSnapshot {
        EventSnapshot(
            localID: event.eventIdentifier ?? "", externalID: event.calendarItemExternalIdentifier ?? "",
            calendarID: event.calendar?.calendarIdentifier ?? "", title: event.title ?? "",
            start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
            location: event.location, notes: event.notes, url: event.url, timeZoneID: event.timeZone?.identifier,
            guests: (event.attendees ?? []).map {
                $0.name ?? $0.url.absoluteString.replacingOccurrences(of: "mailto:", with: "")
            },
            isFree: event.availability == .free, isCancelled: event.status == .canceled,
            reply: reply(of: event), canReply: canReply(to: event),
            isInvitation: isInvitation(event),
            occurrence: event.hasRecurrenceRules || event.isDetached ? event.occurrenceDate : nil)
    }
}
