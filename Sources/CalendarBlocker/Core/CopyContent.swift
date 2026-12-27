import Foundation

struct CopyContent: Codable, Equatable, Sendable {
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let timeZoneID: String?
    var location: String?
    var notes: String?
    var url: URL?
    var isFree = false

    static func busy(_ source: EventSnapshot, tag: String) -> CopyContent {
        CopyContent(title: "Busy", start: source.start, end: source.end, isAllDay: source.isAllDay,
                    timeZoneID: source.timeZoneID, notes: tag)
    }

    /// The same time without the details. It needs no original.
    func redacted(tag: String) -> CopyContent {
        CopyContent(title: "Busy", start: start, end: end, isAllDay: isAllDay, timeZoneID: timeZoneID, notes: tag)
    }

    static func details(_ source: EventSnapshot, tag: String) -> CopyContent {
        // EventKit does not promise an order, and a new order would cause a write on every sync.
        let guests = source.guests.isEmpty ? nil : "Guests: " + source.guests.sorted().joined(separator: ", ")
        let notes = [source.notes.map(withoutMeetMarkers), guests, tag].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: "\n\n")
        return CopyContent(title: source.title, start: source.start, end: source.end, isAllDay: source.isAllDay,
                           timeZoneID: source.timeZoneID, location: source.location,
                           notes: notes, url: source.url, isFree: source.isFree)
    }

    /// Google gives an event with these markers a new Meet link and sends an email about it.
    static func withoutMeetMarkers(_ notes: String) -> String {
        notes.replacing(/\s*(Please do not edit this section\.\s*)?-::~[~:]*::-\s*/, with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Google adds this block to a copy that has a Meet link of its own, and adds it again after every write.
    private static func withoutMeetBlock(_ notes: String) -> String {
        notes.replacing(/-::~[~:]*::-.*?-::~[~:]*::-/.dotMatchesNewlines(), with: "")
    }

    func matches(_ event: EventSnapshot, calendar: Calendar = .current) -> Bool {
        isAllDay == event.isAllDay && sameTime(as: event, calendar)
            && Self.squash(title) == Self.squash(event.title)
            && Self.squash(location) == Self.squash(event.location)
            && Self.squash(notes) == Self.squash(event.notes.map(Self.withoutMeetBlock))
            && url == event.url
    }

    private func sameTime(as event: EventSnapshot, _ calendar: Calendar) -> Bool {
        guard isAllDay else { return start == event.start && end == event.end }
        // An all-day event ends at 23:59:59 or at the next midnight, depending on the account.
        func lastDay(_ start: Date, _ end: Date) -> Date { calendar.startOfDay(for: max(start, end.addingTimeInterval(-1))) }
        return calendar.isDate(start, inSameDayAs: event.start) && lastDay(start, end) == lastDay(event.start, event.end)
    }

    /// Calendar servers change whitespace in text, so a comparison ignores it.
    private static func squash(_ text: String?) -> String {
        (text ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
