import SwiftUI

/// Part of the view and not an alert, because an alert closes the menu bar window.
struct DetailsWarning: View {
    let target: CalendarInfo
    let sourceName: String
    let wholeSeries: Bool
    let share: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading) {
            Label("Are you sure?", systemImage: "exclamationmark.triangle.fill").font(.headline)
            Text("\(target.title) is not a personal calendar. Everyone who can open it can read the title, location, notes, and guest names of \(wholeSeries ? "every event in this series" : "this event") from \(sourceName).")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel", action: cancel).keyboardShortcut(.defaultAction)
                Button("Share details", role: .destructive, action: share)
            }
        }
        .font(.callout)
        .padding(8)
        .background(.red.opacity(0.15), in: .rect(cornerRadius: 6))
        .accessibilityElement(children: .contain)
    }
}
