import Foundation

enum CopyMode: String, Codable, CaseIterable, Sendable {
    case off, busy, details
}

/// The answer of the user to an invitation.
enum Reply: CaseIterable, Sendable {
    case accepted, tentative, declined
}

struct CalendarInfo: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let account: String
    var red = 0.5
    var green = 0.5
    var blue = 0.5
    var isWritable = true
}

struct EventSnapshot: Equatable, Sendable {
    var localID: String
    var externalID: String { didSet { seriesID = Self.seriesID(of: externalID) } }
    var calendarID: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    var location: String?
    var notes: String?
    var url: URL?
    var timeZoneID: String?
    var guests: [String] = []
    var isFree = false
    var isCancelled = false
    /// Nil when the user did not answer, or when the event is not an invitation.
    var reply: Reply?
    var canReply = false
    /// Another person invited the user.
    var isInvitation = false
    var isDeclined: Bool { reply == .declined }
    /// The original date of this occurrence. Nil when the event does not repeat.
    var occurrence: Date?

    /// The same for every occurrence. EventKit appends "/RID=..." to the ID of an occurrence that was edited on its own.
    /// Google adds "_R<date>" when a user changes "this and following events".
    /// Stored, because every lookup compares it and the parsing is slow.
    private(set) var seriesID: String

    init(localID: String, externalID: String, calendarID: String, title: String, start: Date, end: Date,
         isAllDay: Bool = false, location: String? = nil, notes: String? = nil, url: URL? = nil,
         timeZoneID: String? = nil, guests: [String] = [], isFree: Bool = false, isCancelled: Bool = false,
         reply: Reply? = nil, canReply: Bool = false, isInvitation: Bool = false,
         occurrence: Date? = nil) {
        self.localID = localID
        self.externalID = externalID
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.notes = notes
        self.url = url
        self.timeZoneID = timeZoneID
        self.guests = guests
        self.isFree = isFree
        self.isCancelled = isCancelled
        self.reply = reply
        self.canReply = canReply
        self.isInvitation = isInvitation
        self.occurrence = occurrence
        seriesID = Self.seriesID(of: externalID)
    }

    var inboxKey: String { seriesID.isEmpty ? localID : seriesID }
    /// Also true for a copy that the app lost track of.
    var isCopy: Bool { notes?.contains("Ref: cb-") == true }

    private static func seriesID(of externalID: String) -> String {
        externalID.replacing(/\/RID=.*$/, with: "").replacing(/_R\d{8}(T\d{6}Z?)?(?=@|$)/, with: "")
    }
}

/// Finds an event again after a sync, which can change its IDs.
struct EventRef: Codable, Equatable, Sendable {
    let localID: String
    let seriesID: String
    let calendarID: String
    let occurrence: Date?
    let title: String
    let start: Date
    let end: Date

    init(_ event: EventSnapshot) {
        localID = event.localID
        seriesID = event.seriesID
        calendarID = event.calendarID
        occurrence = event.occurrence
        title = event.title
        start = event.start
        end = event.end
    }

    func isExactly(_ event: EventSnapshot) -> Bool {
        guard calendarID == event.calendarID, occurrence == event.occurrence else { return false }
        if !seriesID.isEmpty, seriesID == event.seriesID { return true }
        return occurrence == nil && localID == event.localID
    }

    func find(in events: [EventSnapshot], calendar: Calendar = .current) -> EventSnapshot? {
        let candidates = events.filter { $0.calendarID == calendarID }
        if let exact = candidates.first(where: isExactly) { return exact }

        // When the whole series moves to another time, every occurrence date changes with it.
        if let occurrence {
            let sameDay = candidates.filter {
                guard let other = $0.occurrence, $0.seriesID == seriesID else { return false }
                return calendar.isDate(other, inSameDayAs: occurrence)
            }
            if sameDay.count == 1 { return sameDay[0] }
        }

        let lookalikes = candidates.filter { $0.title == title && $0.start == start && $0.end == end }
        return lookalikes.count == 1 ? lookalikes[0] : nil
    }
}

struct CopyRecord: Codable, Equatable, Sendable {
    var mode: CopyMode
    var ref: EventRef
    var written: CopyContent
    /// A random code in the notes of the copy. It proves that the app made the event.
    var tag: String
    var lastCorrection: Date?
    /// Optional, because older state files do not have it.
    var lastWrite: Date?
    /// The user confirmed the details for this copy, although the calendar is not personal.
    var detailsConfirmed: Bool?
}

struct CopyLink: Codable, Equatable, Sendable {
    var id = UUID()
    var source: EventRef
    /// Keyed by the ID of the target calendar.
    var copies: [String: CopyRecord] = [:]
}

/// Copies every occurrence of a repeating event.
struct SeriesRule: Codable, Equatable, Sendable {
    struct Target: Codable, Equatable, Sendable {
        var mode: CopyMode
        /// The same as in `CopyRecord`, for every copy of the series.
        var detailsConfirmed: Bool?
        /// The app handles each occurrence once, so it does not bring back a copy that the user turned off or deleted.
        var handled: [Date] = []
    }

    let calendarID: String
    let seriesID: String
    var lastSeen: Date
    /// Keyed by the ID of the target calendar.
    var targets: [String: Target] = [:]

    func covers(_ event: EventSnapshot) -> Bool {
        event.occurrence != nil && calendarID == event.calendarID && seriesID == event.seriesID
    }
}

struct AppState: Codable, Equatable, Sendable {
    var links: [CopyLink] = []
    /// Source calendar ID, then target calendar ID.
    var presets: [String: [String: CopyMode]] = [:]
    /// The personal calendars. They receive details without a warning.
    var detailsCalendarIDs: Set<String> = []
    var hiddenCalendarIDs: Set<String> = []
    /// Names a calendar in a message after it disappears.
    var calendarNames: [String: String] = [:]
    /// Optional, because the state files of version 0.1 do not have it.
    var calendarOrder: [String]?
    /// Optional, because older state files do not have it.
    var series: [SeriesRule]?
    /// Optional, because older state files do not have it.
    var hidesDeclined: Bool?
    /// When a sync last saw each event, by calendar ID and series ID. A calendar without an entry is new to the app.
    /// Optional, because older state files do not have it.
    var seenEvents: [String: [String: Date]]?
    /// The series IDs of the events in the inbox, by calendar ID.
    /// Optional, because older state files do not have it.
    var inbox: [String: Set<String>]?
}
