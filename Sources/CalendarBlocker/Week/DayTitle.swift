import SwiftUI

struct DayTitle: View {
    let day: Date
    let isToday: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        Text(day, format: .dateTime.weekday(.abbreviated).day())
            .font(.headline)
            .foregroundStyle(isToday ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 9)
            .padding(.vertical, 2)
            .background { if isToday { Capsule().fill(palette.accent) } }
            .accessibilityAddTraits(.isHeader)
    }
}
