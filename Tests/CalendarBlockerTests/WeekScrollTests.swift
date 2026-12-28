import AppKit
import SwiftUI
import Testing
@testable import CalendarBlocker

/// Scrolls the week offscreen, in a window that never opens.
@MainActor struct WeekScrollTests {
    private let gateway = FakeGateway()
    private let model: AppModel
    private let folder = FileManager.default.temporaryDirectory.appending(path: "scroll-\(UUID().uuidString)")

    init() throws {
        gateway.clock = .now
        model = AppModel(blocker: try Blocker(gateway: gateway, file: StateFile(url: folder.appending(path: "state.json"))))
    }

    private func day(_ offset: Int, from start: Date) throws -> Date {
        try #require(Calendar.current.date(byAdding: .day, value: offset, to: start))
    }

    private func event(_ id: String, at start: Date) -> EventSnapshot {
        EventSnapshot(localID: id, externalID: id, calendarID: "work1", title: id,
                      start: start.addingTimeInterval(36_000), end: start.addingTimeInterval(39_600))
    }

    @Test func loadsTheDaysAroundTheWeekBeforeTheyShow() async throws {
        await model.showWeek(containing: .now)
        let start = try #require(model.firstDay)
        gateway.stored = [event("next", at: try day(8, from: start)), event("far", at: try day(25, from: start))]
        await model.showWeek(containing: .now)
        #expect(model.weekItems.map(\.event.title) == ["next"])
        await model.scrolled(to: try day(3, from: start))
        #expect(model.firstDay == (try day(3, from: start)))
        #expect(model.weekItems.map(\.event.title) == ["next"])
        await model.scrolled(to: try day(7, from: start))
        #expect(model.weekItems.map(\.event.title) == ["next", "far"])
        await model.moveWeek(by: -1)
        #expect(model.firstDay == start)
        model.closeWeek()
        await model.scrolled(to: start)
        #expect(model.firstDay == nil)
    }

    @Test(arguments: [(1030, 11), (970, 9), (1005, 10), (995, 10), (1000, 10), (1100, 11), (1130, 12), (300, 3)])
    func shortSwipeReachesTheNextDay(x: CGFloat, day: CGFloat) {
        #expect(WeekSnap.stop(at: x, from: 1000, step: 100) == day * 100)
    }

    @Test(arguments: [(52.8, 48, 60), (43.2, 48, 36), (49, 48, 48), (47, 48, 48), (48, 48, 48), (100, 48, 120), (240, 200, 240), (24, 40, 24)])
    func oneWheelStepReachesTheNextSize(height: CGFloat, start: CGFloat, size: CGFloat) {
        #expect(WeekSnap.level(of: height, from: start) == size)
    }

    private func swipe(_ scroll: NSScrollView, x: Int32 = 0, y: Int32 = 0) async throws {
        for (index, phase) in ([.began] + Array(repeating: .changed, count: 8) + [.ended] as [CGScrollPhase]).enumerated() {
            let isEnd = phase == .ended
            let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                             wheel1: isEnd ? 0 : y, wheel2: isEnd ? 0 : x, wheel3: 0))
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
            scroll.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
            try await Task.sleep(for: .milliseconds(index == 0 ? 30 : 16))
        }
        try await settle(scroll)
    }

    /// Waits until the position is the same for 300 ms. A busy Mac needs more time for the animation.
    private func settle(_ scroll: NSScrollView) async throws {
        var last = scroll.contentView.bounds.origin
        var still = 0
        for _ in 0..<100 where still < 6 {
            try await Task.sleep(for: .milliseconds(50))
            let now = scroll.contentView.bounds.origin
            still = now == last ? still + 1 : 0
            last = now
        }
    }

    @Test func scrollsTheDaysAndKeepsTheHour() async throws {
        let zoomKey = WeekDays.hourHeightKey
        UserDefaults.standard.removeObject(forKey: zoomKey)
        defer { UserDefaults.standard.removeObject(forKey: zoomKey) }
        await model.showWeek(containing: .now)
        let start = try #require(model.firstDay)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1102, height: 500), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: GeometryReader {
            WeekDays(model: model, now: .now, width: $0.size.width)
        })
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        let content = try #require(window.contentView)
        let scroll = try #require(content.firstScrollView { _ in true })
        var dayWidth: CGFloat = 150
        var offset: CGPoint { scroll.contentView.bounds.origin }
        let first = offset.x / dayWidth
        #expect(abs(first - 104 * 7) < 0.01)
        #expect(offset.y == 7 * WeekDays.defaultHourHeight)

        // The user scrolls by two days, and to another hour.
        scroll.contentView.scroll(to: CGPoint(x: offset.x + 2 * dayWidth, y: 100))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.firstDay == (try day(2, from: start)))

        // The arrow moves by seven days from there.
        await model.moveWeek(by: 1)
        var steps: Set<CGFloat> = []
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(10))
            steps.insert(offset.x)
        }
        // A jump shows at most the old and the new position, so the days slide. A slow CI runner shows few steps.
        #expect(steps.count > 2 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, "\(steps.count) positions")
        #expect(abs(offset.x / dayWidth - first - 9) < 0.01)
        #expect(offset.y == 100)
        #expect(model.firstDay == (try day(9, from: start)))

        // A real scroll event stops at the start of a day.
        let before = offset.x
        try await swipe(scroll, x: -25)
        let stop = offset.x / dayWidth
        #expect(offset.x > before)
        #expect(abs(stop - stop.rounded()) < 0.01)
        #expect(offset.y == 100)
        #expect(model.firstDay == (try day(Int((stop - first).rounded()), from: start)))

        // A new window size keeps the days.
        window.setContentSize(NSSize(width: 1452, height: 500))
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        dayWidth = 200
        #expect(abs(offset.x / dayWidth - stop) < 0.01)
        #expect(offset.y == 100)
        #expect(model.firstDay == (try day(Int((stop - first).rounded()), from: start)))

        // A zoom keeps the time under the pointer, and the days.
        let area = try #require(content.firstSubview(ZoomView.self))
        let header: CGFloat = 36
        for factor in [1.2, 1.2, 1.5, 0.8, 0.7] as [CGFloat] {
            let old = UserDefaults.standard.object(forKey: zoomKey) as? Double ?? WeekDays.defaultHourHeight
            let time = (offset.y + 200) / old
            area.zoom(factor, header + 200, 500)
            try await Task.sleep(for: .milliseconds(60))
            let new = try #require(UserDefaults.standard.object(forKey: zoomKey) as? Double)
            #expect(abs(new - old * factor) < 0.01)
            #expect(abs((offset.y + 200) / new - time) < 0.03)
            #expect(abs((scroll.documentView?.frame.height ?? 0) - header - 24 * new) < 1)
            #expect(abs(offset.x / dayWidth - stop) < 0.01)
        }
        // The end of the zoom stops at a size and at the start of an hour.
        area.end()
        try await Task.sleep(for: .milliseconds(400))
        let size = CGFloat(UserDefaults.standard.double(forKey: zoomKey))
        #expect(WeekSnap.hourHeights.contains(size))
        #expect(abs((scroll.documentView?.frame.height ?? 0) - header - 24 * size) < 1)
        #expect(offset.y > 0)
        #expect(abs(offset.y / size - (offset.y / size).rounded()) < 0.02)
        #expect(abs(offset.x / dayWidth - stop) < 0.01)

        // A vertical swipe stops at the start of an hour, and keeps the day.
        for y in [-3, 3, -20] as [Int32] {
            let hourBefore = (offset.y / size).rounded()
            try await swipe(scroll, y: y)
            let hour = offset.y / size
            #expect(abs(hour - hour.rounded()) < 0.02)
            #expect(y < 0 ? hour > hourBefore + 0.9 : hour < hourBefore - 0.9)
            #expect(abs(offset.x / dayWidth - stop) < 0.01)
        }
        // One step of a mouse wheel moves by one hour.
        let wheelStart = offset.y
        let step = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -1, wheel2: 0, wheel3: 0))
        scroll.scrollWheel(with: try #require(NSEvent(cgEvent: step)))
        try await settle(scroll)
        #expect(abs(offset.y - wheelStart - size) < 1)

        // A fast pinch sends many events before the next layout.
        for _ in 0..<60 { area.zoom(1.1, 500, 500); await Task.yield() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(UserDefaults.standard.double(forKey: zoomKey) == 240)
        for _ in 0..<60 { area.zoom(0.9, 500, 500) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(UserDefaults.standard.double(forKey: zoomKey) == 24)
        #expect(offset.y >= 0 && offset.y <= 24 * 24 + header - 500 + 1)
        #expect(abs(offset.x / dayWidth - stop) < 0.01)
        #expect(model.firstDay == (try day(Int((stop - first).rounded()), from: start)))
    }
}

private extension NSView {
    func firstSubview<T: NSView>(_ type: T.Type) -> T? {
        for view in subviews {
            if let found = view as? T ?? view.firstSubview(type) { return found }
        }
        return nil
    }
}
