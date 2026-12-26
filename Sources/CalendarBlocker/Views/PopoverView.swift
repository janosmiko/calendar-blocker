import SwiftUI

struct PopoverView: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var showsSettings = false
    @State var showsInbox = false

    var body: some View {
        VStack(spacing: 0) {
            header
            weekButton
            Divider()
            ProblemsView(problems: model.problems)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 440, height: 560)
    }

    private var header: some View {
        HStack {
            if !showsSettings { inboxButton }
            Text(showsSettings ? "Settings" : showsInbox ? "Inbox" : "Upcoming events").font(.headline)
            Spacer()
            if !showsSettings, !showsInbox { HighlightButton() }
            Button(showsSettings ? "Done" : "Settings", systemImage: showsSettings ? "checkmark" : "gearshape") {
                showsSettings.toggle()
            }
            .disabled(model.phase != .ready)
            Button("Quit", systemImage: "power") { NSApplication.shared.terminate(nil) }
                .help("Quit. Copies do not follow their originals while the app is closed.")
        }
        .labelStyle(.iconOnly)
        .padding(12)
    }

    private var inboxButton: some View {
        Toggle(isOn: $showsInbox) {
            HStack(spacing: 4) {
                Image(systemName: "tray")
                if model.inboxCount > 0 { Text(model.inboxCount, format: .number) }
            }
        }
        .toggleStyle(.button)
        .help("Show new events that have no copy")
        .accessibilityLabel(model.inboxTitle)
        .disabled(model.phase != .ready)
        .onChange(of: showsInbox) { model.openInInbox(nil) }
    }

    private var weekButton: some View {
        Button {
            openWindow(id: "week")
            // A menu bar app is not active, so its window would open behind the others.
            NSApplication.shared.activate()
        } label: {
            Label("Show calendar week", systemImage: "calendar").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(model.phase != .ready)
        .padding([.horizontal, .bottom], 12)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .starting:
            ProgressView()
        case .noAccess:
            ContentUnavailableView {
                Label("No calendar access", systemImage: "lock")
            } description: {
                Text("Allow full access for Calendar Blocker, then open the app again.")
            } actions: {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                    Link("Open System Settings", destination: url)
                }
            }
        case .failed(let message):
            ContentUnavailableView("Calendar Blocker cannot start", systemImage: "exclamationmark.triangle",
                                   description: Text(message))
        case .ready:
            if showsSettings { SettingsView(model: model) } else { EventListView(model: model, isInbox: showsInbox).id(showsInbox) }
        }
    }
}
