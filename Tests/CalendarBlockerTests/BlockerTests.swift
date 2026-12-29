import Foundation
import Testing
@testable import CalendarBlocker

final class BlockerTests {
    let gateway = FakeGateway()
    let folder = FileManager.default.temporaryDirectory.appending(path: "blocker-\(UUID().uuidString)")
    let blocker: Blocker
    var meeting: EventSnapshot

    init() throws {
        let gateway = gateway
        blocker = try Blocker(gateway: gateway, file: StateFile(url: folder.appending(path: "state.json")),
                              now: { gateway.clock })
        let start = gateway.clock.addingTimeInterval(3600)
        meeting = EventSnapshot(localID: "m", externalID: "ext-m", calendarID: "work4", title: "Secret merger",
                                start: start, end: start.addingTimeInterval(1800), location: "Room 9",
                                notes: "https://meet.example/abc", url: URL(string: "https://example.com/x"),
                                guests: ["Ann", "Bob"])
        gateway.stored = [meeting]
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// Syncs every five minutes, as the app does.
    private func syncThroughGracePeriod() async {
        for _ in 0..<3 {
            _ = await blocker.reconcile()
            gateway.clock += 300
        }
    }

    private func copyEverywhere() async throws {
        _ = try await blocker.setDetailsAllowed(true, calendarID: "personal1")
        #expect(await blocker.setMode(.details, target: "personal1", source: meeting) == nil)
        for target in ["work1", "work2", "work3"] {
            #expect(await blocker.setMode(.busy, target: target, source: meeting) == nil)
        }
    }

    // MARK: Creating

    @Test func copiesDetailsToPersonalAndBusyToTheOtherJobs() async throws {
        try await copyEverywhere()
        let details = try #require(gateway.only(in: "personal1"))
        #expect(details.title == "Secret merger")
        #expect(details.location == "Room 9")
        #expect(details.notes?.hasPrefix("https://meet.example/abc\n\nGuests: Ann, Bob\n\nRef: cb-") == true)
        #expect(details.url == meeting.url)
        #expect(details.guests.isEmpty)
        for target in ["work1", "work2", "work3"] {
            let busy = try #require(gateway.only(in: target))
            #expect(busy.title == "Busy")
            #expect(busy.start == meeting.start && busy.end == meeting.end)
            #expect(busy.location == nil && busy.url == nil)
            #expect(busy.notes?.wholeMatch(of: /Ref: cb-[0-9a-f]{12}/) != nil)
        }
        #expect(gateway.only(in: "work4") == meeting)
    }

    @Test func detailsKeepTheMeetCodeWithoutTheLinks() async throws {
        let marker = "-::~:~::~:~:~:~::~:~::-"
        meeting.notes = """
        Agenda

        \(marker)
        Join with Google Meet: https://meet.google.com/abc-defg-hij?authuser=0
        Or dial: 123
        More phone numbers: https://tel.meet/abc-defg-hij?pin=456&hs=7

        Please do not edit this section.
        \(marker)
        """
        meeting.location = "https://meet.google.com/abc-defg-hij"
        meeting.url = URL(string: "https://meet.google.com/abc-defg-hij")
        gateway.stored = [meeting]
        try await copyEverywhere()
        let details = try #require(gateway.only(in: "personal1"))
        #expect(details.location == "Google Meet code: abc-defg-hij")
        #expect(details.url == nil)
        #expect(details.notes?.hasPrefix("""
        Agenda

        Google Meet code: abc-defg-hij
        Or dial: 123

        Guests: Ann, Bob

        Ref: cb-
        """) == true)
    }

    @Test func meetCodeThatIsOnlyInTheURLMovesToTheNotes() async throws {
        meeting.notes = nil
        meeting.url = URL(string: "https://meet.google.com/abc-defg-hij")
        gateway.stored = [meeting]
        try await copyEverywhere()
        let details = try #require(gateway.only(in: "personal1"))
        #expect(details.url == nil)
        #expect(details.notes?.hasPrefix("Google Meet code: abc-defg-hij\n\nGuests: Ann, Bob\n\nRef: cb-") == true)
    }

    @Test func meetLinksInOtherFormsAlsoBecomeCodes() async throws {
        meeting.title = "Sync meet.google.com/abc-defg-hij"
        meeting.notes = "Join (HTTPS://Meet.Google.com/abc-defg-hij?authuser=0). Notes: https://example.com/a?b=1"
        gateway.stored = [meeting]
        try await copyEverywhere()
        let details = try #require(gateway.only(in: "personal1"))
        #expect(details.title == "Sync Google Meet code: abc-defg-hij")
        #expect(details.notes?.hasPrefix(
            "Join (Google Meet code: abc-defg-hij). Notes: https://example.com/a?b=1\n\nGuests") == true)
        _ = await blocker.reconcile()
        #expect(gateway.updates == 0)
    }

    @Test func detailsNeverReachACalendarWithoutThePermission() async throws {
        _ = await blocker.setMode(.details, target: "work1", source: meeting)
        #expect(gateway.only(in: "work1")?.title == "Busy")
        #expect(gateway.only(in: "work1")?.notes?.hasPrefix("Ref: cb-") == true)
    }

    @Test func revokedPermissionTurnsDetailsIntoBusy() async throws {
        try await copyEverywhere()
        _ = try await blocker.setDetailsAllowed(false, calendarID: "personal1")
        let copy = try #require(gateway.only(in: "personal1"))
        #expect(copy.title == "Busy" && copy.notes?.hasPrefix("Ref: cb-") == true && copy.location == nil && copy.url == nil)
    }

    @Test func offDeletesOnlyThatCopy() async throws {
        try await copyEverywhere()
        _ = await blocker.setMode(.off, target: "work2", source: meeting)
        #expect(gateway.stored.count == 4)
        #expect(!gateway.stored.contains { $0.calendarID == "work2" })
    }

    @Test func switchingTheModeKeepsOneCopy() async throws {
        try await copyEverywhere()
        _ = await blocker.setMode(.busy, target: "personal1", source: meeting)
        #expect(gateway.only(in: "personal1")?.title == "Busy")
    }

    @Test func refusesTheSourceAndReadOnlyCalendars() async throws {
        gateway.calendarList[0].isWritable = false
        #expect(await blocker.setMode(.busy, target: "work4", source: meeting) != nil)
        #expect(await blocker.setMode(.busy, target: "work1", source: meeting) != nil)
        #expect(gateway.stored == [meeting])
    }

    @Test func removesTheCopyWhenTheStateCannotBeSaved() async throws {
        try Data().write(to: folder) // A file in place of the folder makes the save fail.
        #expect(await blocker.setMode(.busy, target: "work1", source: meeting) != nil)
        #expect(gateway.stored == [meeting])
        #expect(await blocker.state.links.isEmpty)
    }

    // MARK: Presets and list

    @Test func presetAppliesTheSameSetToAnotherEvent() async throws {
        try await copyEverywhere()
        try await blocker.savePreset(from: meeting)
        var other = meeting
        other.localID = "n"
        other.externalID = "ext-n"
        other.title = "Second"
        gateway.stored = [other]
        #expect(await blocker.applyPreset(to: other).isEmpty)
        #expect(gateway.only(in: "personal1")?.title == "Second")
        #expect(["work1", "work2", "work3"].allSatisfy { gateway.only(in: $0)?.title == "Busy" })
    }

    @Test func listShowsOriginalsWithTheirModesAndHidesCopies() async throws {
        try await copyEverywhere()
        let items = await blocker.overview(days: 14).items
        #expect(items.map(\.event.localID) == ["m"])
        #expect(items[0].modes == ["personal1": .details, "work1": .busy, "work2": .busy, "work3": .busy])
    }

    @Test func nothingIsCopiedWithoutAClick() async throws {
        #expect(await blocker.reconcile().isEmpty)
        #expect(gateway.stored == [meeting])
    }

    // MARK: Following

    @Test func copiesFollowAMovedAndRenamedOriginal() async throws {
        try await copyEverywhere()
        gateway.edit("m") { $0.start += 86_400 * 5; $0.end += 86_400 * 5; $0.title = "Renamed" }
        #expect(await blocker.reconcile().isEmpty)
        let start = meeting.start.addingTimeInterval(86_400 * 5)
        #expect(gateway.stored.allSatisfy { $0.start == start })
        #expect(gateway.only(in: "personal1")?.title == "Renamed")
        #expect(gateway.only(in: "work1")?.title == "Busy")
    }

    @Test func cancelledOriginalDeletesTheCopiesAtOnce() async throws {
        try await copyEverywhere()
        gateway.edit("m") { $0.isCancelled = true }
        _ = await blocker.reconcile()
        #expect(gateway.stored.map(\.localID) == ["m"])
    }

    @Test func deletedOriginalDeletesTheCopiesAfterTheGracePeriod() async throws {
        try await copyEverywhere()
        gateway.stored.removeAll { $0.localID == "m" }
        _ = await blocker.reconcile()
        #expect(gateway.stored.count == 4)
        await syncThroughGracePeriod()
        #expect(gateway.stored.isEmpty)
    }

    @Test func missingAccountKeepsTheCopies() async throws {
        try await copyEverywhere()
        let accounts = gateway.calendarList
        gateway.stored.removeAll { $0.localID == "m" }
        for list in [accounts.filter { $0.id != "work4" }, []] {
            gateway.calendarList = list
            await syncThroughGracePeriod()
            #expect(gateway.stored.count == 4)
            #expect(await blocker.reconcile().count == (list.isEmpty ? 0 : 1))
        }
    }

    @Test func unchangedCopiesAreNotWritten() async throws {
        try await copyEverywhere()
        _ = await blocker.reconcile()
        #expect(gateway.updates == 0)
    }

    @Test func editedCopyGoesBackToTheOriginal() async throws {
        _ = await blocker.setMode(.busy, target: "work1", source: meeting)
        gateway.edit("copy1") { $0.title = "Lunch"; $0.start -= 600 }
        _ = await blocker.reconcile()
        #expect(gateway.updates == 0)
        gateway.clock += Blocker.correctionPause
        _ = await blocker.reconcile()
        #expect(gateway.only(in: "work1")?.title == "Busy")
        #expect(gateway.only(in: "work1")?.start == meeting.start)
    }

    @Test func meetBlockThatGoogleAddsCausesNoWrite() async throws {
        try await copyEverywhere()
        let copy = try #require(gateway.only(in: "personal1"))
        let marker = "-::~:~::~:~:~:~::~:~::-"
        gateway.edit(copy.localID) {
            $0.notes! += "\n\n\(marker)\nJoin with Google Meet: https://meet.google.com/new-link\n\(marker)"
        }
        _ = await blocker.reconcile()
        #expect(gateway.updates == 0)
    }

    @Test func serverThatRewritesTextDoesNotCauseEndlessWrites() async throws {
        try await copyEverywhere()
        for _ in 0..<48 {
            gateway.edit("copy1") { $0.notes = "rewritten by the server" }
            _ = await blocker.reconcile()
            _ = await blocker.reconcile()
            gateway.clock += 3600
        }
        #expect(gateway.updates == 2)
    }

    @Test func deletedCopyIsNotCreatedAgain() async throws {
        _ = await blocker.setMode(.busy, target: "work1", source: meeting)
        gateway.stored.removeAll { $0.calendarID == "work1" }
        await syncThroughGracePeriod()
        #expect(gateway.stored == [meeting])
        #expect(await blocker.state.links.isEmpty)
    }

    @Test func failedWriteIsReportedAndRetried() async throws {
        _ = await blocker.setMode(.busy, target: "work1", source: meeting)
        gateway.edit("m") { $0.end += 600 }
        gateway.failsWrites = true
        #expect(await blocker.reconcile().count == 1)
        gateway.failsWrites = false
        #expect(await blocker.reconcile().isEmpty)
        #expect(gateway.only(in: "work1")?.end == meeting.end.addingTimeInterval(600))
    }

    // MARK: Identity

    @Test func findsACopyAfterTheServerChangedItsIDs() async throws {
        _ = await blocker.setMode(.busy, target: "work1", source: meeting)
        gateway.edit("copy1") { $0.localID = "new"; $0.externalID = "ext-new" }
        gateway.edit("m") { $0.end += 600 }
        _ = await blocker.reconcile()
        #expect(gateway.only(in: "work1")?.end == meeting.end.addingTimeInterval(600))
        _ = await blocker.setMode(.off, target: "work1", source: meeting)
        #expect(gateway.stored.count == 1)
    }

    @Test func neverTouchesAUserEventThatLooksLikeTheCopy() async throws {
        _ = await blocker.setMode(.busy, target: "work1", source: meeting)
        var own = try #require(gateway.only(in: "work1"))
        own.localID = "own"
        own.externalID = "ext-own"
        own.notes = nil
        gateway.stored = [meeting, own]
        _ = await blocker.setMode(.off, target: "work1", source: meeting)
        gateway.edit("m") { $0.isCancelled = true }
        await syncThroughGracePeriod()
        #expect(gateway.only(in: "work1") == own)
    }

    @Test func aClickWhileTheCopyIsMissingChangesNothing() async throws {
        _ = await blocker.setMode(.busy, target: "work1", source: meeting)
        let all = gateway.stored
        gateway.stored = [meeting]
        for mode in [CopyMode.busy, .off] {
            #expect(await blocker.setMode(mode, target: "work1", source: meeting) != nil)
            #expect(gateway.stored == [meeting])
        }
        gateway.stored = all
        #expect(await blocker.setMode(.off, target: "work1", source: meeting) == nil)
        #expect(gateway.stored == [meeting])
    }

    @Test func sleepDoesNotCountAsGracePeriod() async throws {
        try await copyEverywhere()
        let all = gateway.stored
        gateway.stored.removeAll { $0.localID == "m" }
        _ = await blocker.reconcile()
        gateway.clock += 1800
        _ = await blocker.reconcile()
        #expect(gateway.stored.count == 4)
        gateway.stored = all
        _ = await blocker.reconcile()
        #expect(gateway.stored == all)
    }

    @Test func followsAnOriginalThatMovedWhileTheMacWasOff() async throws {
        _ = await blocker.setMode(.busy, target: "work1", source: meeting)
        gateway.clock += 3 * 86_400
        gateway.edit("m") { $0.start += 5 * 86_400; $0.end += 5 * 86_400 }
        _ = await blocker.reconcile()
        #expect(gateway.only(in: "work1")?.start == meeting.start.addingTimeInterval(5 * 86_400))
    }

    @Test func revokedPermissionAlsoCoversPastEventsAndMissingOriginals() async throws {
        try await copyEverywhere()
        gateway.stored.removeAll { $0.localID == "m" }
        gateway.calendarList.removeAll { $0.id == "work4" }
        gateway.clock += 60 * 86_400
        gateway.failsWrites = true
        #expect(try await blocker.setDetailsAllowed(false, calendarID: "personal1").count == 1)
        gateway.failsWrites = false
        _ = await blocker.reconcile()
        let copy = try #require(gateway.only(in: "personal1"))
        #expect(copy.title == "Busy" && copy.location == nil && copy.url == nil)
        #expect(copy.notes?.contains("Guests") == false)
    }

    private func series(count: Int = 3) -> [EventSnapshot] {
        (0..<count).map { week in
            var event = meeting
            event.start += Double(week) * 7 * 86_400
            event.end += Double(week) * 7 * 86_400
            event.occurrence = event.start
            return event
        }
    }

    @Test func blocksOneOccurrenceAndFollowsItWhenItMovesAlone() async throws {
        let events = series()
        gateway.stored = events
        _ = await blocker.setMode(.busy, target: "work1", source: events[1])
        #expect(gateway.only(in: "work1")?.start == events[1].start)
        #expect(await blocker.overview(days: 30).items.map(\.modes.count) == [0, 1, 0])

        gateway.stored[1].start += 86_400 * 2
        gateway.stored[1].end += 86_400 * 2
        gateway.stored[1].externalID = "ext-m/RID=123"
        _ = await blocker.reconcile()
        #expect(gateway.only(in: "work1")?.start == events[1].start.addingTimeInterval(86_400 * 2))
    }

    @Test func followsAnOccurrenceWhenTheWholeSeriesMovesByAnHour() async throws {
        let events = series()
        gateway.stored = events
        _ = await blocker.setMode(.busy, target: "work1", source: events[1])
        for index in 0..<3 {
            gateway.stored[index].start += 3600
            gateway.stored[index].end += 3600
            gateway.stored[index].occurrence! += 3600
        }
        _ = await blocker.reconcile()
        #expect(gateway.only(in: "work1")?.start == events[1].start.addingTimeInterval(3600))
    }

    // MARK: Order and old state

    @Test func calendarOrderChangesAndSurvivesAMissingAccount() async throws {
        try await blocker.moveCalendar("personal1", by: -1)
        try await blocker.moveCalendar("work1", by: -1)
        #expect(await blocker.overview(days: 1).calendars.map(\.id) == ["work1", "work2", "work3", "personal1", "work4"])
        let all = gateway.calendarList
        gateway.calendarList.removeAll { $0.id == "personal1" }
        #expect(await blocker.overview(days: 1).calendars.map(\.id) == ["work1", "work2", "work3", "work4"])
        gateway.calendarList = all + [CalendarInfo(id: "new", title: "new", account: "Test")]
        #expect(await blocker.overview(days: 1).calendars.map(\.id) == ["work1", "work2", "work3", "personal1", "work4", "new"])
    }

    @Test func readsAStateFileFromVersion01() throws {
        let file = StateFile(url: folder.appending(path: "old/state.json"))
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"links":[],"presets":{"a":{"b":"details"}},"detailsCalendarIDs":["b"],"hiddenCalendarIDs":[],"calendarNames":{}}"#.utf8)
            .write(to: file.url)
        #expect(try file.load().presets == ["a": ["b": .details]])
    }

    // MARK: State

    @Test func stateSurvivesARestart() async throws {
        try await copyEverywhere()
        let gateway = gateway
        let second = try Blocker(gateway: gateway, file: StateFile(url: folder.appending(path: "state.json")),
                                 now: { gateway.clock })
        #expect(await second.state == blocker.state)
        gateway.edit("m") { $0.isCancelled = true }
        _ = await second.reconcile()
        #expect(gateway.stored.count == 1)
    }

    @Test func damagedStateFileIsAnErrorAndStaysOnDisk() throws {
        let file = StateFile(url: folder.appending(path: "bad/state.json"))
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{".utf8).write(to: file.url)
        #expect(throws: (any Error).self) { try Blocker(gateway: gateway, file: file) }
        #expect(try Data(contentsOf: file.url) == Data("{".utf8))
    }

    @Test func allDayEndFormsCountAsEqual() {
        let day = Calendar.current.startOfDay(for: gateway.clock)
        var event = meeting
        event.isAllDay = true
        event.start = day
        event.end = day.addingTimeInterval(86_399)
        let content = CopyContent.busy(event, tag: "t")
        var copy = EventSnapshot(localID: "c", externalID: "c", calendarID: "work1", title: "Busy", start: day,
                                 end: day.addingTimeInterval(86_400), isAllDay: true, notes: "t")
        #expect(content.matches(copy))
        copy.end += 86_400
        #expect(!content.matches(copy))
    }

    @Test func declinedEventIsHiddenOnlyWhenAskedAndWithoutCopies() async throws {
        gateway.stored[0].reply = .declined
        #expect(await blocker.overview(days: 2).items.count == 1)
        try await blocker.setHidesDeclined(true)
        #expect(await blocker.overview(days: 2).items.isEmpty)
        #expect(await blocker.setMode(.busy, target: "work1", source: gateway.stored[0]) == nil)
        #expect(await blocker.overview(days: 2).items.map(\.modes) == [["work1": .busy]])
        #expect(try StateFile(url: folder.appending(path: "state.json")).load().hidesDeclined == true)
    }

    @Test func replyChangesOnlyTheReplyAndReportsAFailure() async {
        _ = await blocker.setMode(.busy, target: "work1", source: meeting)
        let copy = gateway.only(in: "work1")
        #expect(await blocker.reply(.declined, to: meeting, wholeSeries: false).isEmpty)
        #expect(gateway.only(in: "work4")?.reply == .declined)
        #expect(await blocker.reconcile().isEmpty)
        #expect(gateway.only(in: "work1") == copy)
        gateway.failsWrites = true
        #expect(await blocker.reply(.accepted, to: meeting, wholeSeries: false).count == 1)
        #expect(gateway.only(in: "work4")?.reply == .declined)
    }

    @Test func confirmedDetailsCoverOnlyThatCopy() async throws {
        #expect(await blocker.setMode(.details, target: "work2", source: meeting) == nil)
        #expect(gateway.only(in: "work2")?.title == "Busy")
        #expect(await blocker.setMode(.details, target: "work2", source: meeting, confirmed: true) == nil)
        gateway.edit("m") { $0.title = "New title" }
        #expect(await blocker.reconcile().isEmpty)
        #expect(gateway.only(in: "work2")?.title == "New title")

        var other = meeting
        other.localID = "o"
        other.externalID = "ext-o"
        gateway.stored.append(other)
        try await blocker.savePreset(from: meeting)
        #expect(await blocker.overview(days: 2).presets == ["work4": ["work2": .busy]])
        #expect(await blocker.applyPreset(to: other).isEmpty)
        #expect(gateway.stored.filter { $0.calendarID == "work2" }.map(\.title).sorted() == ["Busy", "New title"])
    }

    @Test func busyOrTheEndOfThePermissionAlsoEndsAConfirmation() async throws {
        for step in 0...1 {
            _ = await blocker.setMode(.details, target: "work2", source: meeting, confirmed: true)
            #expect(gateway.only(in: "work2")?.title == "Secret merger")
            if step == 0 {
                _ = await blocker.setMode(.busy, target: "work2", source: meeting)
            } else {
                _ = try await blocker.setDetailsAllowed(false, calendarID: "work2")
            }
            _ = await blocker.reconcile()
            #expect(gateway.only(in: "work2")?.title == "Busy")
        }
    }
}
