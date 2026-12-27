import SwiftUI

struct WeekDayColumn: View {
    let model: AppModel
    let day: Date
    let blocks: [DayLayout.Block]
    let now: Date
    let hourHeight: CGFloat
    @Environment(\.palette) private var palette

    private var isToday: Bool { Calendar.current.isDate(day, inSameDayAs: now) }

    var body: some View {
        GeometryReader { proxy in
            ForEach(blocks) { block in
                let width = (proxy.size.width - 4) / CGFloat(block.columns)
                let height = CGFloat(block.endMinute - block.startMinute) / 60 * hourHeight - 2
                WeekEventView(model: model, item: block.item, height: height, isPast: block.item.event.end < now)
                    .frame(width: max(width - 2, 1), height: height)
                    .offset(x: 2 + CGFloat(block.column) * width,
                            y: CGFloat(block.startMinute) / 60 * hourHeight + 1)
            }
            if isToday { nowLine }
        }
        .frame(maxWidth: .infinity)
        .background(isToday ? palette.marker.opacity(0.07) : .clear)
        .background { hourLines }
        .overlay(alignment: .leading) { Divider() }
    }

    private var hourLines: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { _ in
                Divider().frame(height: hourHeight, alignment: .top)
                    .overlay { if WeekSnap.timeStep(hourHeight) < hourHeight { Divider().opacity(0.4) } }
            }
        }
    }

    private var nowLine: some View {
        let time = Calendar.current.dateComponents([.hour, .minute], from: now)
        let y = (CGFloat(time.hour ?? 0) + CGFloat(time.minute ?? 0) / 60) * hourHeight
        return HStack(spacing: 0) {
            Circle().frame(width: 8, height: 8)
            Rectangle().frame(height: 2)
        }
        .foregroundStyle(palette.marker)
        .offset(x: -4, y: y - 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
