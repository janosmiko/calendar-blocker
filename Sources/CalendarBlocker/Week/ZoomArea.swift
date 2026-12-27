import AppKit
import SwiftUI

/// Reports a pinch, or a scroll with Command, over the view behind which it lies.
struct ZoomArea: NSViewRepresentable {
    let zoom: (_ factor: CGFloat, _ y: CGFloat, _ height: CGFloat) -> Void
    let end: () -> Void

    func makeNSView(context: Context) -> ZoomView { ZoomView() }
    func updateNSView(_ view: ZoomView, context: Context) { (view.zoom, view.end) = (zoom, end) }
}

final class ZoomView: NSView {
    var zoom: (_ factor: CGFloat, _ y: CGFloat, _ height: CGFloat) -> Void = { _, _, _ in }
    var end: () -> Void = {}
    private var monitor: Any?
    /// The choice at the start of a scroll applies until it stops, also if the user releases Command.
    private var isZooming = false
    private var isPinching = false
    private var wheelEnd: Task<Void, Never>?

    override var isFlipped: Bool { true }

    // The scroll view is above this view and takes the events first, so only a monitor sees them.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: [.magnify, .scrollWheel]) { [weak self] event in
            nonisolated(unsafe) let event = event
            return MainActor.assumeIsolated { self?.uses(event) ?? false } ? nil : event
        }
    }

    /// Returns true if the event is a zoom, so that the week does not scroll too.
    func uses(_ event: NSEvent) -> Bool {
        guard let window, event.window === window else { return false }
        let place = convert(event.locationInWindow, from: nil)
        let isInside = bounds.contains(place)
        if event.type == .magnify {
            if event.phase.isEmpty || event.phase.contains(.began) { isPinching = isInside }
            guard isPinching else { return false }
            zoom(max(1 + event.magnification, 0.1), place.y, bounds.height)
            if Self.isLast(event) { end() }
            return true
        }
        if !event.momentumPhase.isEmpty { return isZooming }
        // A mouse wheel has no phases, so each step is a new scroll.
        if event.phase.isEmpty || event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            isZooming = isInside && event.modifierFlags.contains(.command)
        }
        guard isZooming else { return false }
        let delta = event.scrollingDeltaY
        if delta != 0 { zoom(Self.factor(delta: delta, isPrecise: event.hasPreciseScrollingDeltas), place.y, bounds.height) }
        if event.phase.isEmpty { endAfterPause() } else if Self.isLast(event) { end() }
        return true
    }

    private static func isLast(_ event: NSEvent) -> Bool {
        event.phase.contains(.ended) || event.phase.contains(.cancelled)
    }

    /// A mouse wheel does not report its last step.
    private func endAfterPause() {
        wheelEnd?.cancel()
        wheelEnd = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { self?.end() }
        }
    }

    static func factor(delta: CGFloat, isPrecise: Bool) -> CGFloat {
        if isPrecise { return exp(delta * 0.005) }
        // A slow wheel step reports 0.1 lines and a fast one more than 10.
        return exp((delta < 0 ? -1 : 1) * min(max(abs(delta), 1), 3) * 0.1)
    }
}
