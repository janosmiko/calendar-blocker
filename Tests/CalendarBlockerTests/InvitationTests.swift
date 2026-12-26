import Foundation
import Testing
import UserNotifications
@testable import CalendarBlocker

final class InvitationTests {
    let gateway = FakeGateway()
    let folder = FileManager.default.temporaryDirectory.appending(path: "invite-\(UUID().uuidString)")
    let blocker: Blocker

    init() throws {
        let gateway = gateway
        blocker = try Blocker(gateway: gateway, file: StateFile(url: folder.appending(path: "state.json")),
                              now: { gateway.clock })
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func invitation(_ id: String, day: Double = 1, series: Bool = false) -> EventSnapshot {
        let start = gateway.clock + day * 86_400
        return EventSnapshot(localID: id, externalID: id, calendarID: "work4", title: id, start: start, end: start + 1800,
                             isInvitation: true, occurrence: series ? start : nil)
    }

    @Test func remindsOnceAndNotAboutInvitationsFromBeforeTheFirstSync() async throws {
        gateway.stored = [invitation("old")]
        #expect(await blocker.newEvents().isEmpty)
        gateway.stored += [invitation("new")]
        #expect(await blocker.newEvents().map(\.title) == ["new"])
        #expect(await blocker.newEvents().isEmpty)
        let gateway = gateway
        let second = try Blocker(gateway: gateway, file: StateFile(url: folder.appending(path: "state.json")),
                                 now: { gateway.clock })
        #expect(await second.newEvents().isEmpty)
    }

    @Test func seriesCountsOnceAndAlsoAfterAnOutageOfDays() async {
        _ = await blocker.newEvents()
        let series = (1...5).map { invitation("weekly", day: Double($0) * 7, series: true) }
        gateway.stored = series
        #expect(await blocker.newEvents().map(\.start) == [series[0].start])
        gateway.stored = []
        gateway.clock += 3 * 86_400
        _ = await blocker.newEvents()
        gateway.stored = series
        #expect(await blocker.newEvents().isEmpty)
    }

    @Test func skipsEventsThatNeedNoReminder() async throws {
        _ = await blocker.newEvents()
        var copy = invitation("copy"), declined = invitation("declined"), allDay = invitation("allDay"), hidden = invitation("hidden")
        copy.notes = "Ref: cb-0123456789ab"
        declined.reply = .declined
        allDay.isAllDay = true
        hidden.calendarID = "work3"
        try await blocker.setHidden(true, calendarID: "work3")
        let blocked = invitation("blocked")
        gateway.stored = [copy, declined, allDay, hidden, blocked, invitation("past", day: -1)]
        _ = await blocker.setMode(.busy, target: "work1", source: blocked)
        #expect(await blocker.newEvents().isEmpty)
    }

    @Test func findsTheEventOfAReminder() async {
        let event = invitation("a")
        gateway.stored = [event]
        #expect(await blocker.event(calendarID: "work4", seriesID: "a", start: event.start) == event)
        #expect(await blocker.event(calendarID: "work4", seriesID: "a", start: event.start + 3600) == nil)
    }

    @Test func manyInvitationsGiveOneNotification() throws {
        let overview = Overview(presets: ["work4": ["work1": .busy]])
        let events = (0..<4).map { invitation("e\($0)") }
        #expect(InvitationNotifier.requests(events, in: overview).map(\.content.title) == ["4 new invitations"])
        let single = try #require(InvitationNotifier.requests([events[0]], in: overview).first)
        #expect(single.content.categoryIdentifier == "preset")
        #expect(InvitationNotifier.requests([events[0]], in: Overview()).first?.content.categoryIdentifier == "")
        #expect(InvitationNotifier.action("preset", single.content.userInfo)
            == .applyPreset(calendarID: "work4", seriesID: "e0", start: events[0].start))
        #expect(InvitationNotifier.action(UNNotificationDefaultActionIdentifier, single.content.userInfo) == .open(events[0].start))
        #expect(InvitationNotifier.action(UNNotificationDismissActionIdentifier, single.content.userInfo) == nil)
    }

    @MainActor @Test func reminderActionsBlockTheEventOrOpenItsWeek() async throws {
        let event = invitation("a"), other = invitation("b")
        gateway.stored = [event, other]
        _ = await blocker.setMode(.busy, target: "work1", source: other)
        try await blocker.savePreset(from: other)
        let model = AppModel(blocker: blocker)
        await model.handle(.applyPreset(calendarID: "work4", seriesID: "a", start: event.start))
        #expect(gateway.stored.count { $0.calendarID == "work1" } == 2)
        #expect(model.weekRequest == nil)
        await model.handle(.applyPreset(calendarID: "work4", seriesID: "gone", start: event.start))
        #expect(model.weekRequest == event.start)
        #expect(model.problems.count == 1)
    }

    @Test func inboxKeepsAnEventUntilItIsBlockedDeclinedOrIgnored() async throws {
        gateway.stored = [invitation("old")]
        _ = await blocker.newEvents()
        #expect(await blocker.inbox().isEmpty)
        var own = invitation("own")
        own.isInvitation = false
        gateway.stored += [own, invitation("b", day: 2), invitation("c", day: 3), invitation("d", day: 4)]
        _ = await blocker.newEvents()
        #expect(await blocker.inbox().map(\.event.title) == ["own", "b", "c", "d"])

        _ = await blocker.setMode(.busy, target: "work1", source: own)
        _ = await blocker.reply(.declined, to: gateway.stored[2], wholeSeries: false)
        try await blocker.ignore(gateway.stored[3])
        _ = await blocker.newEvents()
        #expect(await blocker.inbox().map(\.event.title) == ["d"])
        // A copy that the user turns off again was a decision, so the event does not come back.
        _ = await blocker.setMode(.off, target: "work1", source: own)
        _ = await blocker.newEvents()
        #expect(await blocker.inbox().map(\.event.title) == ["d"])
        gateway.clock += 5 * 86_400
        #expect(await blocker.inbox().isEmpty)
    }

    @Test func openEventStaysInTheInboxUntilTheUserClosesIt() async throws {
        _ = await blocker.newEvents()
        gateway.stored = (0..<3).map { invitation("weekly", day: 1 + Double($0) * 7, series: true) }
        _ = await blocker.newEvents()
        let item = try #require(await blocker.inbox().first)
        #expect(await blocker.inbox().count == 1)
        _ = await blocker.setSeriesMode(.busy, target: "work1", source: item.event)
        _ = await blocker.newEvents(openID: item.id)
        #expect(await blocker.inbox(openID: item.id).map(\.seriesModes) == [["work1": .busy]])
        #expect(await blocker.inbox().isEmpty)
        _ = await blocker.newEvents()
        #expect(await blocker.inbox(openID: item.id).isEmpty)
    }
}
