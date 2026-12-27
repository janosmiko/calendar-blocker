import SwiftUI

/// The only view that always exists, so it opens the week window after a click on a reminder and applies the theme.
struct MenuBarLabel: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Theme.key) private var theme = Theme.system

    var body: some View {
        HStack {
            Image(systemName: "calendar.badge.lock").accessibilityLabel("Calendar Blocker")
            if model.inboxCount > 0 {
                Text(model.inboxCount, format: .number).accessibilityLabel("\(model.inboxCount) events in the inbox")
            }
        }
            .onChange(of: theme, initial: true) { NSApplication.shared.appearance = theme.appearance }
            .onChange(of: model.weekRequest) { _, date in
                guard date != nil else { return }
                openWindow(id: "week")
                NSApplication.shared.activate()
            }
    }
}
