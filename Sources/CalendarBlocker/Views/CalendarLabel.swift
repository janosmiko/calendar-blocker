import SwiftUI

extension CalendarInfo {
    var color: Color { Color(red: red, green: green, blue: blue) }
}

/// Many accounts name their calendar "Calendar", so the label also shows the account.
struct CalendarLabel: View {
    let calendar: CalendarInfo

    var body: some View {
        HStack {
            Image(systemName: "circle.fill")
                .foregroundStyle(calendar.color)
                .imageScale(.small)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(calendar.title).lineLimit(1)
                Text(calendar.account).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}
