import SwiftUI

struct WeekDayColumn: View {
    let model: AppModel
    let blocks: [DayLayout.Block]

    var body: some View {
        GeometryReader { proxy in
            ForEach(blocks) { block in
                let width = (proxy.size.width - 4) / CGFloat(block.columns)
                let height = CGFloat(block.endMinute - block.startMinute) / 60 * WeekView.hourHeight - 2
                WeekEventView(model: model, item: block.item, height: height)
                    .frame(width: max(width - 2, 1), height: height)
                    .offset(x: 2 + CGFloat(block.column) * width,
                            y: CGFloat(block.startMinute) / 60 * WeekView.hourHeight + 1)
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) { Divider() }
    }
}
