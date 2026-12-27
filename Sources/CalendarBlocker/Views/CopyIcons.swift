import SwiftUI

extension CopyMode {
    var symbol: String { self == .details ? "doc.text.fill" : "lock.fill" }
}

/// One icon per copy, in the color of its target calendar.
struct CopyIcons: View {
    let copies: [(calendar: CalendarInfo, mode: CopyMode)]
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        HStack(spacing: 3) {
            ForEach(copies, id: \.calendar.id) { copy in
                Image(systemName: copy.mode.symbol)
                    .foregroundStyle(copy.calendar.color)
                    .contentTransition(reducesMotion ? .opacity : .symbolEffect(.replace))
                    .transition(Motion.pop(reduced: reducesMotion))
            }
        }
        .animation(Motion.quick, value: copies.map { "\($0.calendar.id) \($0.mode)" })
    }
}

extension Overview {
    /// Hidden calendars stay in the list, because a copy in a hidden calendar still exists.
    func copies(of item: EventItem) -> [(calendar: CalendarInfo, mode: CopyMode)] {
        calendars.compactMap { calendar in item.modes[calendar.id].map { (calendar, $0) } }
    }
}

extension [(calendar: CalendarInfo, mode: CopyMode)] {
    var places: [String] { map { "\($0.mode == .details ? "Details" : "Busy") in \($0.calendar.title)" } }
}
