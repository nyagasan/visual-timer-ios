import SwiftUI

/// Colours taken verbatim from `original/visual-timer.html`.
enum Palette {
    /// body background `#f5f5f2`
    static let background = Color(hex: 0xF5F5F2)
    /// body text `#30372d`
    static let text = Color(hex: 0x30372D)
    /// `small` / hint `#74786e`
    static let secondary = Color(hex: 0x74786E)
    /// button border `#d8dad3`
    static let border = Color(hex: 0xD8DAD3)
    /// button hover `#e9ece4` (used as pressed state)
    static let pressed = Color(hex: 0xE9ECE4)
    /// focus ring `#718561`
    static let focus = Color(hex: 0x718561)
    /// tabs background `#e8e9e3`
    static let tabs = Color(hex: 0xE8E9E3)
    /// device body `#e5e6df`, border/shadow `#c9cdc0`
    static let device = Color(hex: 0xE5E6DF)
    static let deviceEdge = Color(hex: 0xC9CDC0)
    /// LCD `#d1d9c3`, LCD border `#b3bea4`
    static let lcd = Color(hex: 0xD1D9C3)
    static let lcdEdge = Color(hex: 0xB3BEA4)
    /// dark green `#354330` (bars, primary button, LCD ink)
    static let dark = Color(hex: 0x354330)
    /// primary hover `#475740`
    static let darkPressed = Color(hex: 0x475740)
    /// empty bar `#35433018` (dark green at 0x18/0xFF alpha)
    static let track = Color(hex: 0x354330).opacity(Double(0x18) / 255)
    /// section divider `#dddfd6`
    static let divider = Color(hex: 0xDDDFD6)
    /// selected preset `#e3eadd` / `#8e9e81`
    static let selectedFill = Color(hex: 0xE3EADD)
    static let selectedEdge = Color(hex: 0x8E9E81)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
