import SwiftUI

extension Color {
    /// 0xRRGGBB in sRGB.
    init(yearReviewHex hex: UInt32, opacity: Double = 1) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

extension YearReviewPalette {
    static var inkColor: Color { Color(yearReviewHex: ink) }
    static var softInkColor: Color { Color(yearReviewHex: softInk) }
    static var fadedInkColor: Color { Color(yearReviewHex: fadedInk) }
    static var cardColor: Color { Color(yearReviewHex: card) }
    static func shadowColor(_ opacity: Double) -> Color { Color(yearReviewHex: shadow, opacity: opacity) }
}
