import SwiftUI

/// "Not blocked" has a thick line and a tint that pulse. "Partly blocked" has moving dashes.
struct HighlightBorder: View {
    let highlight: Highlight
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        Group {
            if reducesMotion {
                RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
                    .strokeBorder(.primary, style: highlight == .noCopies ? StrokeStyle(lineWidth: 3) : StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            } else {
                MovingLine(highlight: highlight, cornerRadius: cornerRadius)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Core Animation moves the line outside of the app process. A SwiftUI clock also runs while the menu is closed.
private struct MovingLine: NSViewRepresentable {
    let highlight: Highlight
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> MovingLineView { MovingLineView(highlight: highlight, cornerRadius: cornerRadius) }

    func updateNSView(_ view: MovingLineView, context: Context) {
        view.color = Color.primary.resolve(in: context.environment).cgColor
    }
}

final class MovingLineView: NSView {
    static let secondsPerLap = 3.0

    let line = CAShapeLayer()
    var color = CGColor(gray: 0, alpha: 1) {
        didSet { if color != oldValue { move() } }
    }
    private let highlight: Highlight
    private let cornerRadius: CGFloat

    init(highlight: Highlight, cornerRadius: CGFloat) {
        self.highlight = highlight
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        line.fillColor = nil
        line.lineWidth = highlight == .noCopies ? 4 : 1.5
        layer?.addSublayer(line)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        move()
    }

    // A layer loses its animations when it leaves its window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        move()
    }

    private func move() {
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        guard rect.width > 2 * cornerRadius, rect.height > 2 * cornerRadius else { return line.path = nil }
        line.strokeColor = color
        line.path = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

        let animation = highlight == .noCopies ? pulse() : movingDashes(around: rect)
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        // All borders share one position, and a reload does not restart them.
        animation.timeOffset = CACurrentMediaTime().truncatingRemainder(dividingBy: Self.secondsPerLap)
        line.add(animation, forKey: "lap")
    }

    /// The layer holds the strong end of the pulse.
    private func pulse() -> CAAnimation {
        let tint = color.copy(alpha: 0.18)
        line.fillColor = tint
        let width = CABasicAnimation(keyPath: "lineWidth")
        width.fromValue = 1.5
        width.toValue = line.lineWidth
        let fill = CABasicAnimation(keyPath: "fillColor")
        fill.fromValue = color.copy(alpha: 0)
        fill.toValue = tint
        let animation = CAAnimationGroup()
        animation.animations = [width, fill]
        // Two pulses in one lap.
        animation.duration = Self.secondsPerLap / 4
        animation.autoreverses = true
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return animation
    }

    private func movingDashes(around rect: CGRect) -> CAAnimation {
        let length = 2 * (rect.width + rect.height) - (8 - 2 * .pi) * cornerRadius
        // A whole number of dashes, so the line has no visible start.
        let step = length / (length / 8).rounded()
        line.lineDashPattern = [step * 0.625, step * 0.375].map { NSNumber(value: $0) }

        let animation = CABasicAnimation(keyPath: "lineDashPhase")
        animation.fromValue = 0
        animation.toValue = -step * 4
        animation.duration = Self.secondsPerLap
        return animation
    }
}

private struct Highlighted: ViewModifier {
    let highlight: Highlight?
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if let highlight {
                    HighlightBorder(highlight: highlight, cornerRadius: cornerRadius)
                        .id(highlight)
                        // The border grows and fades when the last copy is there.
                        .transition(reducesMotion ? .opacity : .scale(scale: 1.06).combined(with: .opacity))
                }
            }
            .animation(Motion.slide, value: highlight)
    }
}

extension View {
    func highlightBorder(_ highlight: Highlight?, cornerRadius: CGFloat) -> some View {
        modifier(Highlighted(highlight: highlight, cornerRadius: cornerRadius))
    }
}
