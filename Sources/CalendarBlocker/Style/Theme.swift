import SwiftUI

enum Theme: String, CaseIterable {
    case system, tokyoNight, tokyoNightStorm

    static let key = "theme"

    var title: String {
        switch self {
        case .system: "System"
        case .tokyoNight: "Tokyo Night (light and dark)"
        case .tokyoNightStorm: "Tokyo Night Storm (always dark)"
        }
    }

    /// Nil follows the system.
    var appearance: NSAppearance? { self == .tokyoNightStorm ? NSAppearance(named: .darkAqua) : nil }

    func palette(for scheme: ColorScheme) -> Palette? {
        switch self {
        case .system: nil
        case .tokyoNight: scheme == .dark ? .storm : .day
        case .tokyoNightStorm: .storm
        }
    }
}

/// Based on github.com/folke/tokyonight.nvim. Text keeps the system colors, because macOS derives button fills and lines from them.
struct Palette: Equatable {
    let background: UInt32
    /// The fill of selected controls. macOS draws white text on it.
    let accent: UInt32
    /// Accent for button titles and lines on the background.
    let marker: UInt32

    static let storm = Palette(background: 0x24283B, accent: 0x3D59A1, marker: 0x7AA2F7)
    static let day = Palette(background: 0xE1E2E7, accent: 0x1F6FD8, marker: 0x1B5FBA)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension Palette? {
    var accent: Color { map { Color(hex: $0.accent) } ?? .accentColor }
    var marker: Color { map { Color(hex: $0.marker) } ?? .accentColor }
}

extension EnvironmentValues {
    @Entry var palette: Palette?
}

private struct Themed: ViewModifier {
    @AppStorage(Theme.key) private var theme = Theme.system
    @Environment(\.colorScheme) private var scheme

    // One view for all themes. With a branch, a new theme would reset the open settings.
    func body(content: Content) -> some View {
        let palette = theme.palette(for: scheme)
        let background = palette.map { Color(hex: $0.background) }
        content
            .environment(\.palette, palette)
            .tint(palette.map { Color(hex: $0.marker) })
            .scrollContentBackground(palette == nil ? .automatic : .hidden)
            .backgroundStyle(background ?? Color(nsColor: .windowBackgroundColor))
            .background((background ?? .clear).ignoresSafeArea())
    }
}

extension View {
    /// Every window and popover needs this at its root.
    func themed() -> some View { modifier(Themed()) }
}
