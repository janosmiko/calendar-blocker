import SwiftUI

struct InboxButton: View {
    let model: AppModel
    @State private var showsInbox = false

    var body: some View {
        Button(model.inboxTitle, systemImage: "tray") { showsInbox.toggle() }
            .help("Show new events that have no copy")
            .popover(isPresented: $showsInbox, arrowEdge: .bottom) {
                VStack(spacing: 0) {
                    // The popover covers the week window, so a failure must show here too.
                    ProblemsView(problems: model.problems)
                    EventListView(model: model, isInbox: true)
                }
                .frame(width: 440, height: 480)
                .themed()
                .onDisappear { model.openInInbox(nil) }
            }
    }
}
