import AppKit
import SwiftUI
import Testing
@testable import CalendarBlocker

/// Draws the views offscreen. Set RENDER_DIR to keep the images.
@MainActor struct RenderTests {
    @Test func drawsTheListAnExpandedEventAndSettings() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "render-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let gateway = FakeGateway()
        gateway.clock = .now
        let start = Date.now.addingTimeInterval(3600)
        gateway.stored = [EventSnapshot(localID: "m", externalID: "m", calendarID: "work4", title: "Planning",
                                        start: start, end: start.addingTimeInterval(1800))]
        for (index, color) in [(1.0, 0.2, 0.2), (0.2, 0.7, 0.2), (0.9, 0.6, 0), (0.2, 0.4, 1), (0.6, 0.2, 0.8)].enumerated() {
            (gateway.calendarList[index].red, gateway.calendarList[index].green, gateway.calendarList[index].blue) = color
        }
        let blocker = try Blocker(gateway: gateway, file: StateFile(url: folder.appending(path: "state.json")))
        _ = try await blocker.setDetailsAllowed(true, calendarID: "personal1")
        _ = await blocker.setMode(.details, target: "personal1", source: gateway.stored[0])
        _ = await blocker.setMode(.busy, target: "work1", source: gateway.stored[0])
        let model = AppModel(blocker: blocker)
        await model.sync()
        #expect(model.inbox.isEmpty)
        let item = try #require(model.overview.items.first)
        #expect(item.modes == ["personal1": .details, "work1": .busy])

        await model.showWeek(containing: start)
        #expect(model.weekItems.map(\.modes) == [item.modes])
        let monday = try #require(model.weekStart)
        for (index, (day, hour, length)) in [(0, 9.0, 1.0), (0, 9.5, 1.5), (1, 8.0, 0.5), (2, 10.0, 2.0), (3, 0.0, 24.0)].enumerated() {
            let from = monday.addingTimeInterval(Double(day) * 86_400 + hour * 3600)
            let event = EventSnapshot(localID: "w\(index)", externalID: "w\(index)", calendarID: "work\(index % 3 + 2)",
                                      title: "Meeting \(index)", start: from, end: from.addingTimeInterval(length * 3600),
                                      isAllDay: length == 24)
            gateway.stored.append(event)
            _ = await blocker.setMode(.busy, target: "work1", source: event)
            _ = await blocker.setMode(.details, target: "personal1", source: event)
        }
        let sunday = monday.addingTimeInterval(6 * 86_400 + 20 * 3600)
        for (index, target) in [nil, "work1"].enumerated() {
            let event = EventSnapshot(localID: "h\(index)", externalID: "h\(index)", calendarID: "work4", title: "Late \(index)",
                                      start: sunday.addingTimeInterval(Double(index) * 5400 - 43_200),
                                      end: sunday.addingTimeInterval(Double(index) * 5400 - 39_600))
            gateway.stored.append(event)
            if let target { _ = await blocker.setMode(.busy, target: target, source: event) }
        }
        await model.sync()
        #expect(model.weekItems.count == 8)
        // A registered default is not saved to disk.
        UserDefaults.standard.register(defaults: [Highlight.key: true])
        try draw(WeekView(model: model).frame(width: 1100, height: 760), "week")
        try draw(PopoverView(model: model), "list")
        #expect(model.inbox.map(\.event.title) == ["Late 0"])
        try draw(PopoverView(model: model, showsInbox: true), "inbox")
        try draw(EventRow(model: model, item: item, isExpanded: true, toggle: {}).padding().frame(width: 440, height: 360), "row")
        var repeating = item
        repeating = EventItem(event: { var event = item.event; event.occurrence = event.start; event.reply = .tentative; event.canReply = true; return event }(), modes: item.modes)
        try draw(EventRow(model: model, item: repeating, isExpanded: true, toggle: {}).padding().frame(width: 440, height: 400), "series")
        try draw(DetailsWarning(target: gateway.calendarList[1], sourceName: "work1", wholeSeries: false, share: {}, cancel: {})
            .padding().frame(width: 420), "warning")
        try draw(SettingsView(model: model).frame(width: 440, height: 560), "settings")
    }

    private func draw(_ view: some View, _ name: String) throws {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        #expect(image.pixelsWide > 0)
        if let folder = ProcessInfo.processInfo.environment["RENDER_DIR"] {
            try image.representation(using: .png, properties: [:])?
                .write(to: URL(filePath: folder).appending(path: "\(name).png"))
        }
    }
}
