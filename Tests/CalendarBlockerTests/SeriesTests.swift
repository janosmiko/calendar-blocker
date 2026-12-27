import Foundation
import Testing
@testable import CalendarBlocker

final class SeriesTests {
    static let week: TimeInterval = 7 * 86_400

    let gateway = FakeGateway()
    let folder = FileManager.default.temporaryDirectory.appending(path: "series-\(UUID().uuidString)")
    let blocker: Blocker
    let events: [EventSnapshot]

    init() throws {
        let gateway = gateway
        blocker = try Blocker(gateway: gateway, file: StateFile(url: folder.appending(path: "state.json")),
                              now: { gateway.clock })
        events = Self.series(from: gateway.clock + 3600, every: Self.week, count: 30)
        gateway.stored = events
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private static func series(from start: Date, every step: TimeInterval, count: Int) -> [EventSnapshot] {
        (0..<count).map { index in
            let start = start + Double(index) * step
            return EventSnapshot(localID: "s", externalID: "s@google.com", calendarID: "work4", title: "Weekly",
                                 start: start, end: start + 1800, notes: "secret", occurrence: start)
        }
    }

    private func copies(_ calendarID: String = "work1") -> [EventSnapshot] {
        gateway.stored.filter { $0.calendarID == calendarID }.sorted { $0.start < $1.start }
    }

    private func sync(for time: TimeInterval = 900) async {
        for _ in 0...Int(time / 300) {
            _ = await blocker.reconcile()
            gateway.clock += 300
        }
    }

    /// Stops after 20 batches, so that an error does not run forever.
    private func finishBatches() async {
        for _ in 0..<20 where await blocker.hasMoreWork {
            gateway.clock += Blocker.batchPause
            _ = await blocker.reconcile()
        }
    }

    @Test func copiesTheNext90DaysAsSingleEvents() async {
        #expect(await blocker.setSeriesMode(.busy, target: "work1", source: events[2]).isEmpty)
        #expect(copies().map(\.start) == events.prefix(13).map(\.start))
        #expect(copies().allSatisfy { $0.title == "Busy" && $0.occurrence == nil })
        let item = await blocker.overview(days: 5).items.first
        #expect(item?.modes == ["work1": .busy] && item?.seriesModes == ["work1": .busy])
    }

    @Test func addsLaterOccurrencesAsTimePasses() async {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        gateway.clock += Self.week * 2
        _ = await blocker.reconcile()
        #expect(copies().map(\.start) == events.prefix(15).map(\.start))
        _ = await blocker.reconcile()
        #expect(copies().count == 15)
    }

    @Test func anOccurrenceThatIsTurnedOffOrDeletedStaysGone() async {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        #expect(await blocker.setMode(.off, target: "work1", source: events[1]) == nil)
        let deleted = copies()[3]
        gateway.stored.removeAll { $0 == deleted }
        await sync()
        #expect(copies().count == 11)
        #expect(!copies().contains { $0.start == events[1].start || $0.start == deleted.start })
    }

    @Test func offForAllDeletesEveryFutureCopyAndNoOriginal() async {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        _ = await blocker.setSeriesMode(.busy, target: "work2", source: events[0])
        #expect(await blocker.setSeriesMode(.off, target: "work1", source: events[5]).isEmpty)
        await finishBatches()
        #expect(copies().isEmpty)
        #expect(copies("work2").count == 13)
        #expect(copies("work4") == events)
    }

    @Test func detailsNeedThePermissionAndEndWithIt() async throws {
        _ = await blocker.setSeriesMode(.details, target: "personal1", source: events[0])
        #expect(copies("personal1").allSatisfy { $0.title == "Busy" })
        _ = try await blocker.setDetailsAllowed(true, calendarID: "personal1")
        _ = await blocker.setSeriesMode(.details, target: "personal1", source: events[0])
        await finishBatches()
        #expect(copies("personal1").count == 13)
        #expect(copies("personal1").allSatisfy { $0.title == "Weekly" })
        _ = try await blocker.setDetailsAllowed(false, calendarID: "personal1")
        gateway.clock += Self.week
        _ = await blocker.reconcile()
        #expect(copies("personal1").count == 14)
        #expect(copies("personal1").allSatisfy { $0.title == "Busy" && $0.notes?.contains("secret") == false })
    }

    @Test func seriesThatMovesByAnHourKeepsItsCopiesAndItsExceptions() async {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        _ = await blocker.setMode(.off, target: "work1", source: events[1])
        for index in gateway.stored.indices where gateway.stored[index].calendarID == "work4" {
            gateway.stored[index].start += 3600
            gateway.stored[index].end += 3600
            gateway.stored[index].occurrence! += 3600
        }
        await sync()
        let expected = events.prefix(13).map { $0.start + 3600 }.filter { $0 != events[1].start + 3600 }
        #expect(copies().map(\.start) == expected)
    }

    @Test func followsAGoogleSeriesThatWasSplitToAnotherDay() async {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        for index in 4..<30 {
            gateway.stored[index].externalID = "s_R20270215T090000@google.com"
            gateway.stored[index].start += 86_400
            gateway.stored[index].end += 86_400
            gateway.stored[index].occurrence! += 86_400
        }
        let expected = gateway.stored.prefix(13).map(\.start)
        await sync()
        #expect(copies().prefix(12).map(\.start) == Array(expected.prefix(12)))
        #expect(Set(copies().map(\.start)).count == copies().count)
    }

    @Test func deletedSeriesDeletesItsCopies() async {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        gateway.stored.removeAll { $0.calendarID == "work4" }
        await sync()
        #expect(gateway.stored.isEmpty)
    }

    @Test func dailySeriesIsCopiedInBatches() async {
        let daily = Self.series(from: gateway.clock + 3600, every: 86_400, count: 200)
        gateway.stored = daily
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: daily[0])
        #expect(copies().count == Blocker.batch)
        _ = await blocker.reconcile()
        #expect(copies().count == Blocker.batch)
        await finishBatches()
        #expect(copies().map(\.start) == daily.prefix(90).map(\.start))
    }

    @Test func changesAndDeletionsAlsoWaitForTheNextBatch() async throws {
        let daily = Self.series(from: gateway.clock + 3600, every: 86_400, count: 60)
        gateway.stored = daily
        _ = try await blocker.setDetailsAllowed(true, calendarID: "work1")
        _ = await blocker.setSeriesMode(.details, target: "work1", source: daily[0])
        await finishBatches()

        gateway.clock += Blocker.batchPause
        for index in gateway.stored.indices where gateway.stored[index].calendarID == "work4" {
            gateway.stored[index].title = "Renamed"
        }
        _ = await blocker.reconcile()
        #expect(copies().count { $0.title == "Renamed" } == Blocker.batch)
        await finishBatches()
        #expect(copies().allSatisfy { $0.title == "Renamed" })

        gateway.clock += Blocker.batchPause
        _ = try await blocker.setDetailsAllowed(false, calendarID: "work1")
        #expect(copies().count { $0.title == "Busy" } == Blocker.batch)
        await finishBatches()
        #expect(copies().allSatisfy { $0.title == "Busy" && $0.notes?.contains("secret") == false })

        gateway.clock += Blocker.batchPause
        _ = await blocker.setSeriesMode(.off, target: "work1", source: daily[0])
        #expect(copies().count == 60 - Blocker.batch)
        await finishBatches()
        #expect(copies().isEmpty)
    }

    @Test func failedWritesGiveOneMessageAndAreRetried() async {
        gateway.failsWrites = true
        #expect(await blocker.setSeriesMode(.busy, target: "work1", source: events[0]).count == 1)
        #expect(await !blocker.hasMoreWork)
        gateway.failsWrites = false
        #expect(await blocker.reconcile().isEmpty)
        #expect(copies().count == 13)
    }

    @Test func presetAppliesToTheWholeSeries() async throws {
        _ = await blocker.setMode(.busy, target: "work2", source: events[0])
        try await blocker.savePreset(from: events[0])
        #expect(await blocker.applyPresetToSeries(of: events[0]).isEmpty)
        #expect(copies("work2").count == 13)
    }

    @Test func ruleSurvivesARestart() async throws {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        let gateway = gateway
        let second = try Blocker(gateway: gateway, file: StateFile(url: folder.appending(path: "state.json")),
                                 now: { gateway.clock })
        gateway.clock += Self.week
        _ = await second.reconcile()
        #expect(copies().count == 14)
    }

    @Test func seriesThatComesBackAfterALongOutageIsCopiedAgain() async {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        gateway.stored.removeAll { $0.calendarID == "work4" }
        await sync()
        #expect(copies().isEmpty)
        gateway.stored += events
        await sync(for: 0)
        #expect(copies().map(\.start) == events.prefix(13).map(\.start))
    }

    @Test func copyThatIsMissingWhenItsOriginalIsCancelledIsDeletedLater() async {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        let hidden = copies()[2]
        gateway.stored.removeAll { $0 == hidden }
        let index = gateway.stored.firstIndex { $0.calendarID == "work4" && $0.start == hidden.start }!
        gateway.stored[index].isCancelled = true
        await sync(for: 0)
        gateway.stored.append(hidden)
        await sync(for: 0)
        #expect(copies().count == 12)
        #expect(!copies().contains(hidden))
    }

    @Test func offForAllAlsoDeletesACopyThatIsMissingAtThatMoment() async {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        let hidden = copies()[2]
        gateway.stored.removeAll { $0 == hidden }
        _ = await blocker.setSeriesMode(.off, target: "work1", source: events[0])
        #expect(await blocker.overview(days: 30).items.allSatisfy { $0.modes.isEmpty })
        gateway.stored.append(hidden)
        await finishBatches()
        #expect(copies().isEmpty)
        #expect(copies("work4") == events)
    }

    @Test func offForAllCoversASeriesThatMovedBeforeTheSync() async {
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        for index in gateway.stored.indices where gateway.stored[index].calendarID == "work4" {
            gateway.stored[index].start += 3600
            gateway.stored[index].end += 3600
            gateway.stored[index].occurrence! += 3600
        }
        let moved = gateway.stored.first { $0.calendarID == "work4" }!
        _ = await blocker.setSeriesMode(.off, target: "work1", source: moved)
        await finishBatches()
        #expect(copies().isEmpty)
    }

    @Test func failedChangeToBusyIsRetriedAndHidesTheDetails() async throws {
        _ = try await blocker.setDetailsAllowed(true, calendarID: "personal1")
        _ = await blocker.setSeriesMode(.details, target: "personal1", source: events[0])
        gateway.failsWrites = true
        #expect(await !blocker.setSeriesMode(.busy, target: "personal1", source: events[0]).isEmpty)
        gateway.failsWrites = false
        // Without originals, only the check for the permission can hide the details.
        gateway.stored.removeAll { $0.calendarID == "work4" }
        _ = try await blocker.setDetailsAllowed(false, calendarID: "personal1")
        await finishBatches()
        #expect(copies("personal1").count == 13)
        #expect(copies("personal1").allSatisfy { $0.title == "Busy" && $0.notes?.contains("secret") == false })
    }

    @Test func hiddenDeclinedOccurrencesAreNotCopiedUntilTheUserAcceptsThem() async throws {
        try await blocker.setHidesDeclined(true)
        gateway.stored[1].reply = .declined
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: events[0])
        #expect(copies().count == 12)
        #expect(await blocker.overview(days: 10).items.count == 1)
        gateway.stored[1].reply = .accepted
        _ = await blocker.reconcile()
        #expect(copies().count == 13)
    }

    @Test func replyCoversOneOccurrenceOrTheWholeSeries() async {
        #expect(await blocker.reply(.declined, to: events[1], wholeSeries: false).isEmpty)
        #expect(gateway.stored.filter { $0.reply == .declined }.map(\.start) == [events[1].start])
        #expect(await blocker.reply(.accepted, to: events[1], wholeSeries: true).isEmpty)
        #expect(gateway.stored.allSatisfy { $0.reply == .accepted })
    }

    @Test func confirmedDetailsCoverTheWholeSeriesAndLaterOccurrences() async {
        _ = await blocker.setSeriesMode(.busy, target: "work2", source: events[0])
        _ = await blocker.setSeriesMode(.details, target: "work2", source: events[0], confirmed: true)
        gateway.clock += Self.week
        _ = await blocker.reconcile()
        #expect(copies("work2").count == 14)
        #expect(copies("work2").allSatisfy { $0.title == "Weekly" })
        _ = await blocker.setSeriesMode(.details, target: "work2", source: events[2])
        #expect(copies("work2").filter { $0.end > gateway.clock }.allSatisfy { $0.title == "Busy" })
    }
}
