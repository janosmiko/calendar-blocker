import Foundation
import Testing
@testable import CalendarBlocker

struct ThemeTests {
    @Test(arguments: [Palette.storm, .day]) func textAndControlsAreReadable(palette: Palette) {
        #expect(contrast(palette == .storm ? 0xFFFFFF : 0, palette.background) >= 7)
        #expect(contrast(0xFFFFFF, palette.accent) >= 4.5)
        #expect(contrast(palette.marker, palette.background) >= 4.5)
    }

    @Test func onlyTokyoNightFollowsTheSystem() {
        #expect(Theme.system.palette(for: .dark) == nil)
        #expect(Theme.tokyoNight.palette(for: .light) == .day)
        #expect(Theme.tokyoNight.palette(for: .dark) == .storm)
        #expect(Theme.tokyoNightStorm.palette(for: .light) == .storm)
        #expect(Theme.allCases.map { $0.appearance != nil } == [false, false, true])
    }

    /// The WCAG contrast ratio.
    private func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            let parts = [16, 8, 0].map { shift -> Double in
                let value = Double(hex >> UInt32(shift) & 0xFF) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        let values = [luminance(first), luminance(second)].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }
}
