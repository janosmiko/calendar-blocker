import AppKit
import SwiftUI
import Testing
@testable import CalendarBlocker

private final class FakeEvent: NSEvent {
    var fakeType = NSEvent.EventType.scrollWheel
    var fakeWindow: NSWindow?
    var place = CGPoint(x: 50, y: 150)
    var flags: NSEvent.ModifierFlags = []
    var fakePhase: NSEvent.Phase = []
    var fakeMomentum: NSEvent.Phase = []
    var delta: CGFloat = 0
    override var type: NSEvent.EventType { fakeType }
    override var window: NSWindow? { fakeWindow }
    override var locationInWindow: NSPoint { place }
    override var modifierFlags: NSEvent.ModifierFlags { flags }
    override var phase: NSEvent.Phase { fakePhase }
    override var momentumPhase: NSEvent.Phase { fakeMomentum }
    override var scrollingDeltaY: CGFloat { delta }
    override var magnification: CGFloat { delta }
    override var hasPreciseScrollingDeltas: Bool { true }
}

@MainActor struct ZoomTests {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: .borderless,
                                  backing: .buffered, defer: true)
    private let view = ZoomView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))

    init() {
        window.isReleasedWhenClosed = false
        window.contentView = view
    }

    private func event(_ delta: CGFloat, flags: NSEvent.ModifierFlags = [], phase: NSEvent.Phase = [],
                       momentum: NSEvent.Phase = []) -> FakeEvent {
        let event = FakeEvent()
        event.fakeWindow = window
        (event.delta, event.flags, event.fakePhase, event.fakeMomentum) = (delta, flags, phase, momentum)
        return event
    }

    @Test func pinchZoomsAtThePointer() {
        var zooms: [[Double]] = []
        view.zoom = { zooms.append([Double($0), Double($1), Double($2)]) }
        let pinch = event(0.25)
        pinch.fakeType = .magnify
        #expect(view.uses(pinch))
        #expect(zooms == [[1.25, 50, 200]])
        pinch.place.y = 300
        #expect(!view.uses(pinch))
        pinch.place.y = 150
        pinch.fakeWindow = nil
        #expect(!view.uses(pinch))
        #expect(zooms.count == 1)
    }

    @Test func reportsTheEndOfAZoomOnce() async throws {
        var ends = 0
        view.end = { ends += 1 }
        for phase in [.began, .changed, .ended] as [NSEvent.Phase] {
            let pinch = event(0.1, phase: phase)
            pinch.fakeType = .magnify
            // The fingers can leave the view before they lift.
            if phase == .ended { pinch.place.y = 300 }
            #expect(view.uses(pinch))
        }
        #expect(ends == 1)
        #expect(view.uses(event(10, flags: .command, phase: .began)))
        #expect(view.uses(event(0, phase: .ended)))
        #expect(ends == 2)
        for _ in 0..<3 { #expect(view.uses(event(10, flags: .command))) }
        #expect(ends == 2)
        try await Task.sleep(for: .milliseconds(400))
        #expect(ends == 3)
    }

    @Test func onlyAScrollThatStartsWithCommandZooms() {
        var factors: [Double] = []
        view.zoom = { factor, _, _ in factors.append(Double(factor)) }
        #expect(!view.uses(event(10)))
        #expect(!view.uses(event(10, phase: .began)))
        #expect(!view.uses(event(10, flags: .command, phase: .changed)))
        #expect(!view.uses(event(10, flags: .command, momentum: .changed)))
        #expect(factors.isEmpty)

        #expect(view.uses(event(10, flags: .command, phase: .began)))
        #expect(view.uses(event(-10, phase: .changed)))
        #expect(factors.count == 2 && factors[0] > 1 && factors[1] < 1)
        // The movement after the fingers lift must not zoom or scroll.
        #expect(view.uses(event(10, momentum: .changed)))
        #expect(factors.count == 2)
        #expect(!view.uses(event(10)))
    }

    @Test func eachWheelStepIsVisibleAndLimited() {
        #expect(ZoomView.factor(delta: 0.1, isPrecise: false) == ZoomView.factor(delta: 1, isPrecise: false))
        #expect(ZoomView.factor(delta: -0.1, isPrecise: false) < 0.95)
        #expect(ZoomView.factor(delta: 40, isPrecise: false) < 1.4)
    }
}
