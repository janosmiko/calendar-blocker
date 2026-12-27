import SwiftUI

enum Motion {
    static let quick = Animation.snappy(duration: 0.2)
    static let slide = Animation.smooth(duration: 0.3)

    static func move(_ edge: Edge, reduced: Bool) -> AnyTransition {
        reduced ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    static func pop(reduced: Bool) -> AnyTransition {
        reduced ? .opacity : .scale(scale: 0.4).combined(with: .opacity)
    }
}
