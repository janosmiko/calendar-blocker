import Foundation

/// Puts the timed events of one day side by side when they overlap.
struct DayLayout: Equatable {
    struct Block: Equatable, Identifiable {
        let item: EventItem
        let startMinute: Int
        let endMinute: Int
        var column = 0
        var columns = 1
        var id: String { item.id }
    }

    /// A shorter block has no space for its title.
    static let shortestBlock = 30
    private static let dayMinutes = 24 * 60

    let allDay: [EventItem]
    let blocks: [Block]

    init(day: Date, items: [EventItem], calendar: Calendar = .current) {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let today = items.filter {
            $0.event.start < dayEnd && ($0.event.end > dayStart || $0.event.start >= dayStart)
        }
        func isLong(_ item: EventItem) -> Bool {
            item.event.isAllDay || item.event.end.timeIntervalSince(item.event.start) >= 86_400
        }
        func minute(_ date: Date) -> Int {
            if date <= dayStart { return 0 }
            if date >= dayEnd { return Self.dayMinutes }
            return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        }
        allDay = today.filter(isLong)
        blocks = Self.arrange(today.filter { !isLong($0) }.map { item in
            let start = min(minute(item.event.start), Self.dayMinutes - Self.shortestBlock)
            return Block(item: item, startMinute: start, endMinute: max(minute(item.event.end), start + Self.shortestBlock))
        })
    }

    private static func arrange(_ blocks: [Block]) -> [Block] {
        var done: [Block] = []
        var group: [Block] = []
        var columnEnds: [Int] = []
        func finished() -> [Block] {
            group.map { block in
                var block = block
                block.columns = columnEnds.count
                return block
            }
        }
        for var block in blocks.sorted(by: { ($0.startMinute, $1.endMinute) < ($1.startMinute, $0.endMinute) }) {
            if let last = columnEnds.max(), block.startMinute >= last {
                done += finished()
                group = []
                columnEnds = []
            }
            if let free = columnEnds.firstIndex(where: { $0 <= block.startMinute }) {
                block.column = free
                columnEnds[free] = block.endMinute
            } else {
                block.column = columnEnds.count
                columnEnds.append(block.endMinute)
            }
            group.append(block)
        }
        return done + finished()
    }
}
