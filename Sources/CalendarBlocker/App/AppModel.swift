import EventKit
import Observation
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
    private(set) var days = 14
    /// The first day of the week in the week window. Nil while the window is closed.
    private(set) var weekStart: Date?
    private(set) var weekItems: [EventItem] = []
    private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled

    @ObservationIgnored private var blocker: Blocker?
    @ObservationIgnored private var pendingSync: Task<Void, Never>?

    init() {}

    init(blocker: Blocker) {
        self.blocker = blocker
        phase = .ready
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
    private func scheduleSync() {
        pendingSync?.cancel()
        pendingSync = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await sync()
        }
    }

    func sync() async {
        guard let blocker else { return }
        repeat {
            syncProblems = await blocker.reconcile()
            await reload()
        } while await blocker.hasMoreWork
    }

    func setMode(_ mode: CopyMode, target: String, event: EventSnapshot, wholeSeries: Bool) {
        Task { await run { await Self.set(mode, target, event, wholeSeries, $0) } }
    }

    private static func set(_ mode: CopyMode, _ target: String, _ event: EventSnapshot, _ wholeSeries: Bool,
                            _ blocker: Blocker) async -> [String] {
        if wholeSeries { return await blocker.setSeriesMode(mode, target: target, source: event) }
        return await [blocker.setMode(mode, target: target, source: event)].compactMap(\.self)
    }

    func allowDetailsAndCopy(to target: String, event: EventSnapshot, wholeSeries: Bool) {
        Task {
            await run {
                _ = try await $0.setDetailsAllowed(true, calendarID: target)
                return await Self.set(.details, target, event, wholeSeries, $0)
            }
        }
    }

    func moveCalendar(_ calendarID: String, by offset: Int) {
        Task { await run { try await $0.moveCalendar(calendarID, by: offset); return [] } }
    }

    func showWeek(containing date: Date) async {
        weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start
        await reload()
    }

    func moveWeek(by weeks: Int) async {
        guard let weekStart, let date = Calendar.current.date(byAdding: .weekOfYear, value: weeks, to: weekStart) else { return }
        await showWeek(containing: date)
    }

    func closeWeek() {
        weekStart = nil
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
        if await blocker.hasMoreWork { await sync() }
    }

    private func reload() async {
        guard let blocker else { return }
        overview = await blocker.overview(days: days)
        guard let start = weekStart, let end = Calendar.current.date(byAdding: .day, value: 7, to: start) else { return }
        let items = await blocker.items(from: start, to: end)
        // A fast second click can select another week while this one loads.
        if weekStart == start { weekItems = items }
    }
}
