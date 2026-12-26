import SwiftUI

@main
struct CalendarBlockerApp: App {
    @State private var model: AppModel

    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        // The popover loads its content on the first click, but copies must follow from launch.
        Task { await model.start() }
    }

    var body: some Scene {
        MenuBarExtra("Calendar Blocker", systemImage: "calendar.badge.lock") {
            PopoverView(model: model)
        }
        .menuBarExtraStyle(.window)

        Window("Calendar Blocker", id: "week") {
            WeekView(model: model)
        }
        .defaultSize(width: 1100, height: 760)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
