import Foundation

extension EventSnapshot {
    var titleText: String { title.isEmpty ? "No title" : title }

    var timeText: String {
        isAllDay ? "All day" : (start..<max(start, end)).formatted(date: .omitted, time: .shortened)
    }
}
