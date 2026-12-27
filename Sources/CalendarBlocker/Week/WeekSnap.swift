import SwiftUI

/// Stops a scroll at the start of a day and of an hour. A short swipe is enough to reach the next one.
struct WeekSnap: ScrollTargetBehavior {
    /// The part of a step that a movement can pass without a move to the next step.
    static let tolerance = 0.1
    static let hourHeights: [CGFloat] = [24, 30, 36, 48, 60, 72, 96, 120, 144, 192, 240]

    let dayWidth: CGFloat
    let hourHeight: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let start = context.originalTarget.rect.origin
        target.rect.origin.x = Self.stop(at: target.rect.minX, from: start.x, step: dayWidth)
        let y = target.rect.minY
        let end = context.contentSize.height - context.containerSize.height
        // The end of the day is seldom at the start of an hour.
        if abs(y - start.y) > 0.5, y > 0, y < end {
            target.rect.origin.y = min(Self.stop(at: y, from: start.y, step: Self.timeStep(hourHeight)), end)
        }
    }

    static func stop(at place: CGFloat, from start: CGFloat, step: CGFloat) -> CGFloat {
        let count = place / step
        if place > start { return (count - tolerance).rounded(.up) * step }
        if place < start { return (count + tolerance).rounded(.down) * step }
        return count.rounded() * step
    }

    /// Half an hour if the hours are high.
    static func timeStep(_ hourHeight: CGFloat) -> CGFloat { hourHeight >= 96 ? hourHeight / 2 : hourHeight }

    /// The size at which a zoom stops. One step of a mouse wheel is enough to reach the next size.
    static func level(of height: CGFloat, from start: CGFloat) -> CGFloat {
        if height > start { return hourHeights.first { $0 * 1.03 >= height } ?? height }
        if height < start { return hourHeights.last { $0 * 0.97 <= height } ?? height }
        return height
    }
}
