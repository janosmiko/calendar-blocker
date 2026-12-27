import Foundation

struct EventItem: Identifiable, Equatable, Sendable {
    let event: EventSnapshot
    let modes: [String: CopyMode]
    /// The modes for all occurrences of a repeating event.
    var seriesModes: [String: CopyMode] = [:]

    var id: String {
        "\(event.calendarID)|\(event.externalID)|\((event.occurrence ?? event.start).timeIntervalSince1970)"
    }
}

struct Overview: Equatable, Sendable {
    var calendars: [CalendarInfo] = []
    var items: [EventItem] = []
    var presets: [String: [String: CopyMode]] = [:]
    var detailsCalendarIDs: Set<String> = []
    var hiddenCalendarIDs: Set<String> = []
    var hidesDeclined = false

    var visibleCalendars: [CalendarInfo] { calendars.filter { !hiddenCalendarIDs.contains($0.id) } }

    func targets(for sourceCalendarID: String) -> [CalendarInfo] {
        visibleCalendars.filter { $0.isWritable && $0.id != sourceCalendarID }
    }
}

actor Blocker {
    /// An account that syncs again drops its events for a while, so a missing event is not a deleted event yet.
    static let grace: TimeInterval = 10 * 60
    /// Some servers rewrite event text. Without these pauses, the app and the server would overwrite each other forever.
    static let correctionPause: TimeInterval = 60 * 60
    static let pauseBetweenCorrections: TimeInterval = 24 * 60 * 60
    /// After a longer pause the Mac slept, and its accounts need time to load again.
    static let longestPause: TimeInterval = 7 * 60
    /// Copies of a series exist this far ahead. Every sync extends them.
    static let seriesDays = 90
    /// A daily series needs hundreds of writes, and Google refuses writes that arrive too fast.
    static let batch = 20
    static let batchPause: TimeInterval = 60
    private static let day: TimeInterval = 24 * 60 * 60

    private let gateway: any CalendarGateway
    private let file: StateFile
    private let now: @Sendable () -> Date
    private(set) var state: AppState
    /// When a sync first missed an event. Keyed by link ID or copy tag. In memory only, so a restart starts again.
    private var missing: [String: Date] = [:]
    private var lastSync = Date.distantPast
    /// True when changes wait for the next batch.
    private(set) var hasMoreWork = false
    private var batchStart = Date.distantPast
    private var writes = 0
    private var rules: [SeriesRule] {
        get { state.series ?? [] }
        set { state.series = newValue }
    }

    init(gateway: any CalendarGateway, file: StateFile, now: @escaping @Sendable () -> Date = { Date() }) throws {
        self.gateway = gateway
        self.file = file
        self.now = now
        state = try file.load()
    }

    // MARK: Reading

    func overview(days: Int) -> Overview {
        let today = Calendar.current.startOfDay(for: now())
        return Overview(calendars: orderedCalendars(),
                        items: items(from: today, to: today.addingTimeInterval(Double(days) * Self.day)),
                        presets: allowedPresets(), detailsCalendarIDs: state.detailsCalendarIDs,
                        hiddenCalendarIDs: state.hiddenCalendarIDs, hidesDeclined: state.hidesDeclined ?? false)
    }

    func items(from: Date, to: Date) -> [EventItem] {
        let visible = Set(gateway.calendars().map(\.id)).subtracting(state.hiddenCalendarIDs)
        let copies = state.links.flatMap { $0.copies.values.map(\.ref) }
        let copiesByCalendar = Dictionary(grouping: copies, by: \.calendarID)
        guard !visible.isEmpty else { return [] }
        return gateway.events(in: visible, from: from, to: to)
            .filter { event in
                !event.isCancelled && !(copiesByCalendar[event.calendarID] ?? []).contains { $0.isExactly(event) }
            }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
            .map(item)
            // A declined event with copies stays visible, because the user needs it to turn the copies off.
            .filter { !isHidden($0.event) || !$0.modes.isEmpty }
    }

    private func item(_ event: EventSnapshot) -> EventItem {
        EventItem(event: event, modes: modes(of: event),
                  seriesModes: ruleIndex(for: event).map { rules[$0].targets.mapValues(\.mode) } ?? [:])
    }

    private func isHidden(_ event: EventSnapshot) -> Bool { event.isDeclined && state.hidesDeclined == true }

    private func modes(of event: EventSnapshot) -> [String: CopyMode] {
        guard let index = linkIndex(for: event) else { return [:] }
        return state.links[index].copies.mapValues(\.mode).filter { $0.value != .off }
    }

    private func orderedCalendars() -> [CalendarInfo] {
        let calendars = gateway.calendars()
        let order = state.calendarOrder ?? []
        let known = order.compactMap { id in calendars.first { $0.id == id } }
        return known + calendars.filter { !order.contains($0.id) }
    }

    // MARK: Inbox

    /// Puts new events in the inbox and returns them. A series counts once.
    /// `openID` is the event that the user has open, so it stays in the inbox after its first copy.
    func newEvents(openID: String? = nil) -> [EventSnapshot] {
        let targets = Overview(calendars: gateway.calendars(), hiddenCalendarIDs: state.hiddenCalendarIDs)
        let all = Set(targets.calendars.map(\.id))
        guard !all.isEmpty else { return [] }
        let before = state
        let events = eventsOfOneYear(in: all)
        let known = state.seenEvents ?? [:]
        // An account that syncs again drops its events for a while, so the app forgets an event only after 30 days.
        var seen = known.mapValues { $0.filter { $0.value > now().addingTimeInterval(-30 * Self.day) } }
        for id in all where seen[id] == nil { seen[id] = [:] }
        var inbox = state.inbox ?? [:]
        let open = events.first { item($0).id == openID }

        var new: [EventSnapshot] = []
        for event in events {
            let last = seen[event.calendarID]?[event.inboxKey]
            // One refresh per day avoids a write to disk on every sync.
            if (last ?? .distantPast) < now().addingTimeInterval(-Self.day) { seen[event.calendarID]?[event.inboxKey] = now() }
            // The first sync of a calendar only records what is there.
            if last == nil, known[event.calendarID] != nil, needsCopy(event),
               !targets.targets(for: event.calendarID).isEmpty, modes(of: event).isEmpty {
                new.append(event)
                inbox[event.calendarID, default: []].insert(event.inboxKey)
            } else if inbox[event.calendarID]?.contains(event.inboxKey) == true, !modes(of: event).isEmpty,
                      event.calendarID != open?.calendarID || event.inboxKey != open?.inboxKey {
                inbox[event.calendarID]?.remove(event.inboxKey)
            }
        }
        state.seenEvents = seen
        state.inbox = Dictionary(uniqueKeysWithValues: inbox.map { id, keys in (id, keys.filter { seen[id]?[$0] != nil }) })
            .filter { !$0.value.isEmpty }
        // After a failed write, the next change saves it. The worst result is a second reminder after a restart.
        if state != before { try? file.save(state) }
        return new
    }

    /// The next occurrence of every new event that has no copy.
    func inbox(openID: String? = nil) -> [EventItem] {
        let inbox = state.inbox ?? [:]
        let calendars = Set(inbox.keys).intersection(gateway.calendars().map(\.id))
        guard !calendars.isEmpty else { return [] }
        let events = eventsOfOneYear(in: calendars)
            .filter { needsCopy($0) && inbox[$0.calendarID]?.contains($0.inboxKey) == true }
        return Dictionary(grouping: events) { [$0.calendarID, $0.inboxKey] }.values
            .compactMap { occurrences in
                let item = item(occurrences[0])
                return item.id == openID || occurrences.allSatisfy { modes(of: $0).isEmpty } ? item : nil
            }
            .sorted { ($0.event.start, $0.event.title) < ($1.event.start, $1.event.title) }
    }

    func ignore(_ event: EventSnapshot) throws {
        state.inbox?[event.calendarID]?.remove(event.inboxKey)
        try file.save(state)
    }

    private func needsCopy(_ event: EventSnapshot) -> Bool {
        !event.isDeclined && !event.isAllDay && !state.hiddenCalendarIDs.contains(event.calendarID)
    }

    private func eventsOfOneYear(in calendarIDs: Set<String>) -> [EventSnapshot] {
        gateway.events(in: calendarIDs, from: now(), to: now().addingTimeInterval(365 * Self.day))
            .filter { !$0.isCancelled && !$0.isCopy && $0.end > now() }
            .sorted { $0.start < $1.start }
    }

    func event(calendarID: String, seriesID: String, start: Date) -> EventSnapshot? {
        gateway.events(in: [calendarID], from: start.addingTimeInterval(-60), to: start.addingTimeInterval(60))
            .first { $0.seriesID == seriesID && $0.start == start }
    }

    // MARK: Settings

    func moveCalendar(_ calendarID: String, by offset: Int) throws {
        var order = orderedCalendars().map(\.id)
        guard let index = order.firstIndex(of: calendarID), order.indices.contains(index + offset) else { return }
        order.swapAt(index, index + offset)
        // A calendar that is missing now keeps a place for its return.
        state.calendarOrder = order + (state.calendarOrder ?? []).filter { !order.contains($0) }
        try file.save(state)
    }

    func setHidden(_ hidden: Bool, calendarID: String) throws {
        if hidden { state.hiddenCalendarIDs.insert(calendarID) } else { state.hiddenCalendarIDs.remove(calendarID) }
        try file.save(state)
    }

    func setHidesDeclined(_ hides: Bool) throws {
        state.hidesDeclined = hides
        try file.save(state)
    }

    /// A preset never copies details to a calendar that is not personal, because it shows no warning.
    private func allowedPresets() -> [String: [String: CopyMode]] {
        state.presets.mapValues { preset in
            Dictionary(uniqueKeysWithValues: preset.map { ($0.key, allowed($0.value, in: $0.key)) })
        }
    }

    /// Existing Details copies in the calendar become Busy when it loses the permission, also the confirmed ones.
    func setDetailsAllowed(_ allowed: Bool, calendarID: String) throws -> [String] {
        if allowed { state.detailsCalendarIDs.insert(calendarID) } else { state.detailsCalendarIDs.remove(calendarID) }
        try file.save(state)
        guard !allowed else { return [] }
        for index in rules.indices where rules[index].targets[calendarID]?.mode == .details {
            rules[index].targets[calendarID] = SeriesRule.Target(
                mode: .busy, handled: rules[index].targets[calendarID]?.handled ?? [])
        }
        for index in state.links.indices { state.links[index].copies[calendarID]?.detailsConfirmed = nil }
        let problems = redactDetails()
        try file.save(state)
        return problems
    }

    func savePreset(from source: EventSnapshot) throws {
        let modes = modes(of: source)
        state.presets[source.calendarID] = modes.isEmpty ? nil : modes
        try file.save(state)
    }

    func reply(_ reply: Reply, to event: EventSnapshot, wholeSeries: Bool) -> [String] {
        do {
            try gateway.reply(reply, to: event, wholeSeries: wholeSeries)
            return []
        } catch {
            return [message(error, target: event.calendarID, title: event.title)]
        }
    }

    // MARK: Copying

    func applyPreset(to source: EventSnapshot) -> [String] {
        guard let preset = state.presets[source.calendarID] else { return [] }
        let existing = linkIndex(for: source).map { Array(state.links[$0].copies.keys) } ?? []
        return Set(preset.keys).union(existing).sorted().compactMap { target in
            setMode(preset[target] ?? .off, target: target, source: source)
        }
    }

    func applyPresetToSeries(of source: EventSnapshot) -> [String] {
        guard let preset = state.presets[source.calendarID] else { return [] }
        let existing = ruleIndex(for: source).map { Array(rules[$0].targets.keys) } ?? []
        return Set(preset.keys).union(existing).sorted().flatMap { target in
            setSeriesMode(preset[target] ?? .off, target: target, source: source)
        }
    }

    /// Changes every future occurrence, also the ones that have a mode of their own in this calendar.
    func setSeriesMode(_ requested: CopyMode, target: String, source: EventSnapshot,
                       confirmed: Bool = false) -> [String] {
        guard source.occurrence != nil, !source.seriesID.isEmpty, target != source.calendarID else { return [] }
        let mode = allowed(requested, in: target, confirmed: confirmed)
        let detailsConfirmed = mode == .details && confirmed ? true : nil
        let index = ruleIndex(for: source) ?? {
            rules.append(SeriesRule(calendarID: source.calendarID, seriesID: source.seriesID, lastSeen: now()))
            return rules.count - 1
        }()
        rules[index].targets[target] = mode == .off ? nil
            : SeriesRule.Target(mode: mode, detailsConfirmed: detailsConfirmed)
        if rules[index].targets.isEmpty { rules.remove(at: index) }

        // The mode is stored first, so a copy that is missing now or fails to change gets it in a later sync.
        for index in state.links.indices {
            let original = state.links[index].source
            guard original.occurrence != nil, original.calendarID == source.calendarID,
                  original.seriesID == source.seriesID, original.end > now() else { continue }
            state.links[index].copies[target]?.mode = mode
            state.links[index].copies[target]?.detailsConfirmed = detailsConfirmed
        }
        var problems = followOriginals() + copySeries()
        do { try file.save(state) } catch { problems.append(message(error, target: target, title: source.title)) }
        return problems
    }

    /// Changes that a click makes to one event do not ask, but they count.
    private func canWrite() -> Bool {
        if abs(now().timeIntervalSince(batchStart)) >= Self.batchPause { writes = 0 }
        if writes >= Self.batch { hasMoreWork = true }
        return writes < Self.batch
    }

    /// Failed writes do not count, because they never reach the server and would block the others.
    private func countWrite() {
        if abs(now().timeIntervalSince(batchStart)) >= Self.batchPause {
            batchStart = now()
            writes = 0
        }
        writes += 1
    }

    /// Creates the copies that the series rules still need, up to one batch.
    private func copySeries() -> [String] {
        let calendars = gateway.calendars()
        let writable = Set(calendars.filter(\.isWritable).map(\.id))
        var problems: [String] = []
        var cache: [String: [EventSnapshot]] = [:]
        rules.removeAll { $0.lastSeen < now().addingTimeInterval(-400 * Self.day) }

        for index in rules.indices {
            let rule = rules[index]
            let events = cache[rule.calendarID] ?? upcoming(in: rule.calendarID, days: Self.seriesDays)
            cache[rule.calendarID] = events
            let occurrences = events.filter { rule.covers($0) && !$0.isCancelled && !isHidden($0) }
            guard !occurrences.isEmpty else { continue }
            if now().timeIntervalSince(rule.lastSeen) > Self.day { rules[index].lastSeen = now() }

            for (id, original) in rule.targets where writable.contains(id) {
                var target = original
                target.handled.removeAll { $0 < now().addingTimeInterval(-30 * Self.day) }
                defer { rules[index].targets[id] = target }
                for event in occurrences {
                    // The tolerance covers a series that moved to another time on the same days.
                    guard let date = event.occurrence,
                          !target.handled.contains(where: { abs($0.timeIntervalSince(date)) < Self.day / 2 })
                    else { continue }
                    if linkIndex(for: event).flatMap({ state.links[$0].copies[id] }) == nil {
                        guard canWrite() else { break }
                        if let problem = setMode(target.mode, target: id, source: event,
                                                     confirmed: target.detailsConfirmed == true) {
                            // The other occurrences would fail too. The next sync tries again.
                            problems.append(problem)
                            break
                        }
                    }
                    target.handled.append(date)
                }
            }
        }
        return problems
    }

    private func upcoming(in calendarID: String, days: Int) -> [EventSnapshot] {
        gateway.events(in: [calendarID], from: now(), to: now().addingTimeInterval(Double(days) * Self.day))
            .filter { $0.end > now() }
            .sorted { $0.start < $1.start }
    }

    private func ruleIndex(for event: EventSnapshot) -> Int? { rules.firstIndex { $0.covers(event) } }

    /// Returns a message when the change failed.
    func setMode(_ requested: CopyMode, target: String, source: EventSnapshot, confirmed: Bool = false) -> String? {
        do {
            guard target != source.calendarID,
                  gateway.calendars().contains(where: { $0.id == target && $0.isWritable })
            else { throw GatewayError.calendarUnavailable }

            let index = linkIndex(for: source)
            let record = index.flatMap { state.links[$0].copies[target] }
            let found = record.flatMap(findCopy)
            // Without this check, Off would forget a copy that still exists, and Busy would add a second one.
            if record != nil, found == nil { throw GatewayError.copyNotFound }
            let mode = allowed(requested, in: target, confirmed: confirmed)
            let detailsConfirmed = mode == .details && confirmed ? true : nil

            if mode == .off {
                guard let index else { return nil }
                if let found {
                    try gateway.delete(localID: found.localID, in: target)
                    countWrite()
                }
                state.links[index].copies[target] = nil
                if state.links[index].copies.isEmpty { state.links.remove(at: index) }
                try file.save(state)
                return nil
            }

            let tag = record?.tag ?? "Ref: cb-" + UUID().uuidString.lowercased().suffix(12)
            let content = content(mode, source, tag: tag)
            if var record, let index, let found {
                let written = try gateway.update(localID: found.localID, in: target, to: content)
                countWrite()
                record.mode = mode
                record.detailsConfirmed = detailsConfirmed
                record.ref = EventRef(written)
                record.written = content
                record.lastWrite = now()
                state.links[index].source = EventRef(source)
                state.links[index].copies[target] = record
                try file.save(state)
            } else {
                try createCopy(CopyRecord(mode: mode, ref: EventRef(source), written: content, tag: tag,
                                          detailsConfirmed: detailsConfirmed), target: target, source: source)
            }
            return nil
        } catch {
            return message(error, target: target, title: source.title)
        }
    }

    private func createCopy(_ new: CopyRecord, target: String, source: EventSnapshot) throws {
        let created = try gateway.create(new.written, in: target)
        countWrite()
        var record = new
        record.lastWrite = now()
        record.ref = EventRef(created)
        let before = state
        let index = linkIndex(for: source) ?? {
            state.links.append(CopyLink(source: EventRef(source)))
            return state.links.count - 1
        }()
        state.links[index].copies[target] = record
        do {
            try file.save(state)
        } catch {
            // A copy that the app does not remember would stay in the calendar forever.
            state = before
            try? gateway.delete(localID: created.localID, in: target)
            throw error
        }
    }

    // MARK: Following the originals

    /// Makes every copy follow its original. Returns messages for the changes that failed.
    func reconcile() -> [String] {
        let before = state
        let calendars = gateway.calendars()
        let present = Set(calendars.map(\.id))
        for calendar in calendars { state.calendarNames[calendar.id] = "\(calendar.title) (\(calendar.account))" }
        var problems = followOriginals() + missingCalendars(present) + copySeries()
        if state != before {
            do { try file.save(state) } catch { problems.append("Could not save the state: \(error.localizedDescription)") }
        }
        return problems
    }

    private func followOriginals() -> [String] {
        if now().timeIntervalSince(lastSync) > Self.longestPause { missing = [:] }
        lastSync = now()
        hasMoreWork = false
        let calendars = gateway.calendars()
        let present = Set(calendars.map(\.id))
        let writable = Set(calendars.filter(\.isWritable).map(\.id))
        var problems = redactDetails()
        var cache: [String: [EventSnapshot]] = [:]
        // `follow` also changes the state, so the loop needs its own copy.
        let links = state.links
        state.links = links.compactMap { link in
            if link.source.end < now().addingTimeInterval(-365 * Self.day) { return nil }
            // Without its calendar, the state of an original is unknown, so its copies stay as they are.
            guard present.contains(link.source.calendarID) else {
                missing[link.id.uuidString] = nil
                return link
            }
            if link.source.end < now().addingTimeInterval(-30 * Self.day) { return link }
            return follow(link, writable: writable, cache: &cache, problems: &problems)
        }
        return problems
    }

    private func follow(_ original: CopyLink, writable: Set<String>, cache: inout [String: [EventSnapshot]],
                        problems: inout [String]) -> CopyLink? {
        var link = original
        let source = findSource(link.source, cache: &cache)
        if source == nil {
            // The copies of a past event block nothing, and the event can still move to a later date.
            guard link.source.end > now(), isGone(link.id.uuidString) else { return link }
        }

        guard let source, !source.isCancelled else {
            for (target, record) in link.copies where writable.contains(target) {
                do {
                    guard let copy = findCopy(record) else {
                        if isGone(record.tag) { link.copies[target] = nil }
                        continue
                    }
                    guard canWrite() else { continue }
                    try gateway.delete(localID: copy.localID, in: target)
                    countWrite()
                    link.copies[target] = nil
                    allowNewCopy(of: link.source, in: target)
                } catch {
                    problems.append(message(error, target: target, title: link.source.title))
                }
            }
            return link.copies.isEmpty ? nil : link
        }

        missing[link.id.uuidString] = nil
        link.source = EventRef(source)
        for (target, record) in link.copies where writable.contains(target) {
            do {
                link.copies[target] = try follow(record, source: source, target: target)
            } catch {
                problems.append(message(error, target: target, title: source.title))
            }
        }
        return link.copies.isEmpty ? nil : link
    }

    /// An original can come back after a slow account sync, and its series must copy it again.
    private func allowNewCopy(of source: EventRef, in target: String) {
        guard let date = source.occurrence, let index = rules.firstIndex(where: {
            $0.calendarID == source.calendarID && $0.seriesID == source.seriesID
        }) else { return }
        rules[index].targets[target]?.handled.removeAll { abs($0.timeIntervalSince(date)) < Self.day / 2 }
    }

    /// Returns nil when the user deleted the copy. The app does not create it again.
    private func follow(_ original: CopyRecord, source: EventSnapshot, target: String) throws -> CopyRecord? {
        var record = original
        guard let copy = findCopy(record) else {
            return isGone(record.tag) ? nil : record
        }
        missing[record.tag] = nil
        record.ref = EventRef(copy)
        if record.mode == .off {
            guard canWrite() else { return record }
            try gateway.delete(localID: copy.localID, in: target)
            countWrite()
            return nil
        }
        record.mode = allowed(record.mode, in: target, confirmed: record.detailsConfirmed == true)

        let wanted = content(record.mode, source, tag: record.tag)
        let originalChanged = wanted != record.written
        if wanted.matches(copy) {
            record.written = wanted
            return record
        }
        guard originalChanged || canCorrect(record), canWrite() else { return record }
        record.ref = EventRef(try gateway.update(localID: copy.localID, in: target, to: wanted))
        countWrite()
        record.written = wanted
        record.lastWrite = now()
        if !originalChanged { record.lastCorrection = now() }
        return record
    }

    private func canCorrect(_ record: CopyRecord) -> Bool {
        now().timeIntervalSince(record.lastWrite ?? .distantPast) >= Self.correctionPause
            && now().timeIntervalSince(record.lastCorrection ?? .distantPast) >= Self.pauseBetweenCorrections
    }

    /// Also covers past events and events whose original is missing. A failed change stays Details, so the next sync retries.
    private func redactDetails() -> [String] {
        let writable = Set(gateway.calendars().filter(\.isWritable).map(\.id))
        var problems: [String] = []
        for index in state.links.indices {
            for (target, original) in state.links[index].copies
            where original.written != original.written.redacted(tag: original.tag)
                && allowed(.details, in: target, confirmed: original.detailsConfirmed == true) != .details
                && writable.contains(target) {
                var record = original
                do {
                    guard let copy = findCopy(record) else {
                        if isGone(record.tag) { state.links[index].copies[target] = nil; continue }
                        throw GatewayError.copyNotFound
                    }
                    guard canWrite() else { continue }
                    let content = record.written.redacted(tag: record.tag)
                    record.ref = EventRef(try gateway.update(localID: copy.localID, in: target, to: content))
                    countWrite()
                    record.lastWrite = now()
                    record.written = content
                    if record.mode == .details { record.mode = .busy }
                    state.links[index].copies[target] = record
                } catch {
                    problems.append(message(error, target: target, title: record.written.title))
                }
            }
        }
        return problems
    }

    private func missingCalendars(_ present: Set<String>) -> [String] {
        // An empty list means that the calendar service did not answer.
        guard !present.isEmpty else { return [] }
        let used = state.links.filter { $0.source.end > now() }.flatMap { [$0.source.calendarID] + $0.copies.keys }
            + rules.flatMap { [$0.calendarID] + $0.targets.keys }
        return Set(used).subtracting(present).sorted().map {
            "\(state.calendarNames[$0] ?? "A calendar") is missing. Its copies do not follow their originals."
        }
    }

    private func isGone(_ key: String) -> Bool {
        let since = missing[key] ?? now()
        missing[key] = since
        return now().timeIntervalSince(since) >= Self.grace
    }

    // MARK: Lookup

    private func linkIndex(for event: EventSnapshot) -> Int? {
        state.links.firstIndex { $0.source.isExactly(event) }
    }

    private func findSource(_ ref: EventRef, cache: inout [String: [EventSnapshot]]) -> EventSnapshot? {
        // A lookup by ID returns the first occurrence of a series, so it works only for single events.
        if ref.occurrence == nil, let event = gateway.event(localID: ref.localID), event.calendarID == ref.calendarID {
            return event
        }
        let events = cache[ref.calendarID] ?? gateway.events(
            in: [ref.calendarID], from: now().addingTimeInterval(-60 * Self.day), to: now().addingTimeInterval(400 * Self.day))
        cache[ref.calendarID] = events
        return ref.find(in: events)
    }

    private func findCopy(_ record: CopyRecord) -> EventSnapshot? {
        let ref = record.ref
        if let event = gateway.event(localID: ref.localID), ref.isExactly(event) { return event }
        let candidates = gateway.events(
            in: [ref.calendarID], from: ref.start.addingTimeInterval(-30 * Self.day), to: ref.end.addingTimeInterval(30 * Self.day)
        ).filter { event in
            event.occurrence == nil && event.guests.isEmpty && event.notes?.contains(record.tag) == true
        }
        return candidates.count == 1 ? candidates[0] : nil
    }

    // MARK: Content

    /// The only place that decides if a calendar receives details.
    private func allowed(_ mode: CopyMode, in target: String, confirmed: Bool = false) -> CopyMode {
        mode == .details && !confirmed && !state.detailsCalendarIDs.contains(target) ? .busy : mode
    }

    private func content(_ mode: CopyMode, _ source: EventSnapshot, tag: String) -> CopyContent {
        mode == .details ? .details(source, tag: tag) : .busy(source, tag: tag)
    }

    private func message(_ error: any Error, target: String, title: String) -> String {
        let name = gateway.calendars().first { $0.id == target }?.title ?? "a missing calendar"
        return "\"\(title)\" in \(name): \(error.localizedDescription)"
    }
}
