import EventKit
import Observation
import os
import ServiceManagement

@MainActor @Observable
final class AppModel {
    enum Phase: Equatable {
        case starting, noAccess, ready
        case failed(String)
    }

    private(set) var phase = Phase.starting
    private(set) var overview = Overview()
    /// Kept apart, because a write starts a sync, and that sync would clear the message about the write.
    private var actionProblems: [String] = []
    private var syncProblems: [String] = []
    var problems: [String] { actionProblems + syncProblems }
    private(set) var inbox: [EventItem] = []
    /// The open event can have a copy already.
    var inboxCount: Int { inbox.count { $0.modes.isEmpty && $0.seriesModes.isEmpty } }
    var inboxTitle: String { inboxCount == 0 ? "Inbox" : "Inbox (\(inboxCount))" }
    /// The open event in the inbox. It stays there until the user closes it, so that it can get more than one copy.
    private(set) var openInboxID: String?
    private(set) var days = 14
    /// The first of the seven days in the week window. Nil while the window is closed.
    private(set) var firstDay: Date?
    /// Days that are loaded before and after the first day, so that a scroll does not show empty days.
    static let loadedDays = 14
    private(set) var weekItems: [EventItem] = []
    /// Changes when a click on a reminder must open the week window.
    private(set) var weekRequest: Date?
    private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled

    @ObservationIgnored private var blocker: Blocker?
    @ObservationIgnored private var notifier: InvitationNotifier?
    /// A click on a reminder can start the app, and then it arrives before the calendars are ready.
    @ObservationIgnored private var earlyAction: InvitationNotifier.Action?
    @ObservationIgnored private var loadedDay: Date?
    @ObservationIgnored private var pendingSync: Task<Void, Never>?

    init() {}

    init(blocker: Blocker) {
        self.blocker = blocker
        phase = .ready
    }

    /// macOS delivers a click that starts the app only if this runs before the launch ends.
    func listenForReminders() {
        notifier = InvitationNotifier { [weak self] in await self?.handle($0) }
    }

    func start() async {
        let gateway = EventKitGateway()
        guard await gateway.requestAccess() else {
            phase = .noAccess
            return
        }
        do {
            blocker = try Blocker(gateway: gateway, file: .standard)
        } catch {
            phase = .failed("Could not read \(StateFile.standard.url.path): \(error.localizedDescription)")
            return
        }
        phase = .ready
        if let action = earlyAction {
            earlyAction = nil
            await handle(action)
        }
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in }) {
                self?.scheduleSync()
            }
        }
        while !Task.isCancelled {
            await sync()
            try? await Task.sleep(for: .seconds(300))
        }
    }

    /// One change in an account sends many notifications, so the app waits for the last one.
    private func scheduleSync(after seconds: TimeInterval = 2) {
        pendingSync?.cancel()
        pendingSync = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await sync()
        }
    }

    func sync() async {
        guard let blocker else { return }
        syncProblems = await blocker.reconcile()
        await reload()
        let invitations = await blocker.newEvents(openID: openInboxID).filter(\.isInvitation)
        inbox = await blocker.inbox(openID: openInboxID)
        do { try await notifier?.send(invitations, in: overview) } catch {
            // The user can turn notifications off in System Settings, so this is not a problem to show.
            Logger().info("No reminder: \(error.localizedDescription)")
        }
        // Last, because this can cancel the task that runs this sync.
        if await blocker.hasMoreWork { scheduleSync(after: Blocker.batchPause) }
    }

    func openInInbox(_ id: String?) {
        openInboxID = id
        Task { await reload() }
    }

    func ignore(_ event: EventSnapshot) {
        Task { await run { try await $0.ignore(event); return [] } }
    }

    func handle(_ action: InvitationNotifier.Action) async {
        guard blocker != nil else {
            earlyAction = action
            return
        }
        switch action {
        case .open(let date):
            weekRequest = date
            await showWeek(containing: date)
        case .applyPreset(let calendarID, let seriesID, let start):
            await run {
                guard let event = await $0.event(calendarID: calendarID, seriesID: seriesID, start: start)
                else { return ["The event from the reminder moved or is gone. The app did not block it."] }
                return event.occurrence == nil ? await $0.applyPreset(to: event) : await $0.applyPresetToSeries(of: event)
            }
            // The user sees no result in a notification, so a failure opens the window that shows it.
            if !actionProblems.isEmpty { await handle(.open(start)) }
        }
    }

    func setMode(_ mode: CopyMode, target: String, event: EventSnapshot, wholeSeries: Bool, confirmed: Bool = false) {
        Task {
            await run {
                if wholeSeries { return await $0.setSeriesMode(mode, target: target, source: event, confirmed: confirmed) }
                return await [$0.setMode(mode, target: target, source: event, confirmed: confirmed)].compactMap(\.self)
            }
        }
    }

    func reply(_ reply: Reply, to event: EventSnapshot, wholeSeries: Bool) {
        Task { await run { await $0.reply(reply, to: event, wholeSeries: wholeSeries) } }
    }

    func moveCalendar(_ calendarID: String, by offset: Int) {
        Task { await run { try await $0.moveCalendar(calendarID, by: offset); return [] } }
    }

    func showWeek(containing date: Date) async {
        firstDay = Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start
        await reload()
    }

    func moveWeek(by weeks: Int) async {
        guard let firstDay, let date = Calendar.current.date(byAdding: .day, value: 7 * weeks, to: firstDay) else { return }
        self.firstDay = date
        await reload()
    }

    /// The user scrolled to this day.
    func scrolled(to day: Date) async {
        guard firstDay != nil else { return }
        firstDay = day
        let distance = loadedDay.flatMap { Calendar.current.dateComponents([.day], from: $0, to: day).day } ?? .max
        if distance.magnitude >= Self.loadedDays / 2 { await reloadWeek() }
    }

    func closeWeek() {
        weekRequest = nil
        firstDay = nil
        loadedDay = nil
        weekItems = []
    }

    func applyPreset(to event: EventSnapshot) {
        Task { await run { await $0.applyPreset(to: event) } }
    }

    func applyPresetToSeries(of event: EventSnapshot) {
        Task { await run { await $0.applyPresetToSeries(of: event) } }
    }

    func savePreset(from event: EventSnapshot) {
        Task { await run { try await $0.savePreset(from: event); return [] } }
    }

    func setHidden(_ hidden: Bool, calendarID: String) {
        Task { await run { try await $0.setHidden(hidden, calendarID: calendarID); return [] } }
    }

    func setHidesDeclined(_ hides: Bool) {
        Task { await run { try await $0.setHidesDeclined(hides); return [] } }
    }

    func setDetailsAllowed(_ allowed: Bool, calendarID: String) {
        Task { await run { try await $0.setDetailsAllowed(allowed, calendarID: calendarID) } }
    }

    func showMoreDays() {
        days = min(days + 14, 365)
        Task { await reload() }
    }

    func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            actionProblems = ["Open at login: \(error.localizedDescription)"]
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func run(_ action: (Blocker) async throws -> [String]) async {
        guard let blocker else { return }
        do { actionProblems = try await action(blocker) } catch { actionProblems = [error.localizedDescription] }
        await reload()
        if await blocker.hasMoreWork { scheduleSync(after: Blocker.batchPause) }
    }

    private func reload() async {
        guard let blocker else { return }
        overview = await blocker.overview(days: days)
        inbox = await blocker.inbox(openID: openInboxID)
        await reloadWeek()
    }

    private func reloadWeek() async {
        guard let blocker, let day = firstDay,
              let start = Calendar.current.date(byAdding: .day, value: -Self.loadedDays, to: day),
              let end = Calendar.current.date(byAdding: .day, value: 7 + Self.loadedDays, to: day) else { return }
        loadedDay = day
        let items = await blocker.items(from: start, to: end)
        // A fast second click can select other days while these load.
        if loadedDay == day { weekItems = items }
    }
}
