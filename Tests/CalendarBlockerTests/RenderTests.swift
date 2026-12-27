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
        let monday = try #require(model.firstDay)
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
        // The events of this week can be past, and the inbox shows only future events.
        let later = monday.addingTimeInterval(30 * 86_400)
        gateway.stored.append(EventSnapshot(localID: "later", externalID: "later", calendarID: "work4", title: "Next month",
                                            start: later, end: later.addingTimeInterval(3600)))
        await model.sync()
        #expect(model.weekItems.count == 8)
        // A registered default is not saved to disk.
        UserDefaults.standard.register(defaults: [Highlight.key: true])
        try await draw(WeekView(model: model).frame(width: 1100, height: 760), "week")
        try await draw(WeekView(model: model).frame(width: 1100, height: 760), "week-scrolled", scrolledBy: CGPoint(x: -230, y: 60))
        for height in [24.0, 120] {
            UserDefaults.standard.register(defaults: [WeekDays.hourHeightKey: height])
            try await draw(WeekView(model: model).frame(width: 1100, height: 600), "week-zoom-\(Int(height))")
        }
        UserDefaults.standard.register(defaults: [WeekDays.hourHeightKey: Double(WeekDays.defaultHourHeight)])
        try await draw(PopoverView(model: model), "list")
        #expect(model.inbox.map(\.event.title).last == "Next month")
        try await draw(PopoverView(model: model, showsInbox: true), "inbox")
        try await draw(EventRow(model: model, item: item, isExpanded: true, toggle: {}).padding().frame(width: 440, height: 360), "row")
        var repeating = item
        repeating = EventItem(event: { var event = item.event; event.occurrence = event.start; event.reply = .tentative; event.canReply = true; return event }(), modes: item.modes)
        try await draw(EventRow(model: model, item: repeating, isExpanded: true, toggle: {}).padding().frame(width: 440, height: 400), "series")
        try await draw(DetailsWarning(target: gateway.calendarList[1], sourceName: "work1", wholeSeries: false, share: {}, cancel: {})
            .padding().frame(width: 420), "warning")
        try await draw(SettingsView(model: model).frame(width: 440, height: 560), "settings")
        for (name, dark) in [("day", false), ("storm", true)] {
            UserDefaults.standard.register(defaults: [Theme.key: Theme.tokyoNight.rawValue])
            try await draw(WeekView(model: model).frame(width: 1100, height: 1350), "week-\(name)", dark: dark)
            try await draw(PopoverView(model: model), "list-\(name)", dark: dark)
            try await draw(EventRow(model: model, item: item, isExpanded: true, toggle: {}).padding().frame(width: 440, height: 360).themed(), "row-\(name)", dark: dark)
            try await draw(SettingsView(model: model).frame(width: 440, height: 560).themed(), "settings-\(name)", dark: dark)
        }
    }

    @Test(arguments: Highlight.allCases) func movesTheBorder(highlight: Highlight) throws {
        let view = MovingLineView(highlight: highlight, cornerRadius: 8)
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 48)
        view.layoutSubtreeIfNeeded()
        let animation = try #require(view.line.animation(forKey: "lap"))
        // The end of a lap must look like its start.
        if highlight == .noCopies {
            let parts = try #require((animation as? CAAnimationGroup)?.animations as? [CABasicAnimation])
            #expect(parts.map(\.keyPath) == ["lineWidth", "fillColor"])
            #expect(animation.autoreverses)
            #expect(view.line.lineDashPattern == nil)
        } else {
            let end = try #require((animation as? CABasicAnimation)?.toValue as? CGFloat)
            let step = try #require(view.line.lineDashPattern).reduce(0) { $0 + $1.doubleValue }
            #expect(abs((end / step).rounded() - end / step) < 0.001)
            #expect(end != 0)
        }
        #expect(animation.repeatCount == .infinity)
        // A size change must not leave the old path.
        view.frame.size.width = 100
        view.layoutSubtreeIfNeeded()
        #expect(view.line.path?.boundingBox.width == 98.5)
    }

    private func draw(_ view: some View, _ name: String, dark: Bool = false, scrolledBy: CGPoint = .zero) async throws {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        // The window never opens, but a scroll view needs one to reach its start position.
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        if scrolledBy != .zero, let scroll = host.firstScrollView(where: { $0.documentView?.frame.width ?? 0 > 10_000 }) {
            let origin = scroll.contentView.bounds.origin
            scroll.contentView.scroll(to: CGPoint(x: origin.x + scrolledBy.x, y: origin.y + scrolledBy.y))
            scroll.reflectScrolledClipView(scroll.contentView)
            try await Task.sleep(for: .milliseconds(300))
        }
        host.layoutSubtreeIfNeeded()
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        #expect(image.pixelsWide > 0)
        // A closed week view clears the week, so it must close before the next one opens.
        window.contentView = nil
        try await Task.sleep(for: .milliseconds(20))
        if let folder = ProcessInfo.processInfo.environment["RENDER_DIR"] {
            try image.representation(using: .png, properties: [:])?
                .write(to: URL(filePath: folder).appending(path: "\(name).png"))
        }
    }
}

extension NSView {
    func firstScrollView(where matches: (NSScrollView) -> Bool) -> NSScrollView? {
        if let scroll = self as? NSScrollView, matches(scroll) { return scroll }
        for view in subviews {
            if let found = view.firstScrollView(where: matches) { return found }
        }
        return nil
    }
}
