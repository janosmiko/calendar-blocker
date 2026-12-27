import AppKit

/// SwiftUI has no way to close the window of a `MenuBarExtra`.
@MainActor enum MenuBarPopup {
    static func close() {
        for item in statusItems {
            if #available(macOS 27, *), item.expandedInterfaceDelegate != nil {
                item.expandedInterfaceSession?.cancel()
            } else if item.button?.state == .on {
                item.button?.performClick(nil)
                return
            }
        }
    }

    /// The property is not public, so a missing one only leaves the popup open.
    static var statusItems: [NSStatusItem] {
        NSApplication.shared.windows
            .filter { $0.responds(to: Selector(("statusItem"))) }
            .compactMap { $0.value(forKey: "statusItem") as? NSStatusItem }
    }
}
