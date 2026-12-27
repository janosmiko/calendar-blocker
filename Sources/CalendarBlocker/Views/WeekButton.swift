import SwiftUI

struct WeekButton: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            MenuBarPopup.close()
            openWindow(id: "week")
            // A menu bar app is not active, so its window would open behind the others.
            NSApplication.shared.activate()
        } label: {
            Label("Show calendar week", systemImage: "calendar").foregroundStyle(.white).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(palette.accent)
        .padding([.horizontal, .bottom], 12)
    }
}
