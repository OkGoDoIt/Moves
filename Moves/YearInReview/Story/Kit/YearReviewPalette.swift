import Foundation

/// The scrapbook's colors, from the mockups' CSS.
enum YearReviewPalette {
    static let paper: UInt32 = 0xF1E6CF
    static let card: UInt32 = 0xFBF6EA
    static let photoPaper: UInt32 = 0xFBF8F0
    static let notebook: UInt32 = 0xFDFBF4
    static let ink: UInt32 = 0x1D1A17
    static let softInk: UInt32 = 0x4A3B2C
    static let fadedInk: UInt32 = 0x7A6B5A
    static let highlighter: UInt32 = 0xF7D04A
    static let sunshine: UInt32 = 0xE9B824
    static let red: UInt32 = 0xD9573F
    static let deepRed: UInt32 = 0xB8382A
    static let stampRed: UInt32 = 0xC44536
    static let penRed: UInt32 = 0xC8342A
    static let orangeRed: UInt32 = 0xE2502F
    static let blue: UInt32 = 0x5B8FD0
    static let deepBlue: UInt32 = 0x2D4A86
    static let penBlue: UInt32 = 0x2F6FB7
    static let ticketBlue: UInt32 = 0x2F5E9E
    static let skyHighlighter: UInt32 = 0x9CC7EE
    static let green: UInt32 = 0x3E8A4F
    static let goodGreen: UInt32 = 0x2E7D4F
    static let land: UInt32 = 0xB5C99A
    static let insetLand: UInt32 = 0xCBD8B4
    static let insetSea: UInt32 = 0xE9EEF0
    static let coast: UInt32 = 0x5D6B4A
    static let wave: UInt32 = 0x4D6D86
    static let amber: UInt32 = 0xF2A541
    static let gold: UInt32 = 0xE8A33D
    static let postmark: UInt32 = 0x7A3A2A
    static let mountain: UInt32 = 0x7FA6C9
    static let ruled: UInt32 = 0xA9C6E3
    static let margin: UInt32 = 0xE59A9A
    static let sticky: UInt32 = 0xF9DD6A
    static let purple: UInt32 = 0x6B4E9B
    static let rust: UInt32 = 0xC8642A
    static let shadow: UInt32 = 0x3C2814

    /// One color per country, by its place in the year (most days first): the first is
    /// the mockup's red, the second its blue, then the stamp colors.
    static let countryColors: [UInt32] = [
        0xD9573F, 0x4F7FC6, 0x2F8C86, 0x6B4E9B, 0x3E8A4F, 0xD9813A, 0xB8527A, 0x5E7A8A, 0xA9780E, 0x8A5A2B
    ]

    /// Darker, deeper versions for names and icons set on a card.
    static let countryInkColors: [UInt32] = [
        0xB8382A, 0x2D4A86, 0x1F6B66, 0x4F3879, 0x2C6B3A, 0xA85F22, 0x8E3A5E, 0x43596A, 0x7C5708, 0x6A431D
    ]

    static func countryColor(at index: Int) -> UInt32 {
        countryColors[((index % countryColors.count) + countryColors.count) % countryColors.count]
    }

    static func countryInk(at index: Int) -> UInt32 {
        countryInkColors[((index % countryInkColors.count) + countryInkColors.count) % countryInkColors.count]
    }

    static func countryColor(for code: String, in stats: YearReviewStats) -> UInt32 {
        guard let index = stats.countries.firstIndex(where: { $0.id == code }) else { return 0x9A8E7E }
        return countryColor(at: index)
    }

    /// Bar colors for ways of travel, from the notebook in the mockup.
    static func modeColor(_ id: String) -> UInt32 {
        switch id {
        case "automotive": return 0xE8873D
        case "walking": return 0x4E9A5B
        case "running": return 0xD9577A
        case "train": return 0x6B4E9B
        case "cycling": return 0x2F8C86
        case "boat": return 0x4F7FC6
        case "swimming": return 0x5BA7C9
        case "motorbike": return 0xC8463A
        case "bus": return 0xA9780E
        default: return 0x9A8E7E
        }
    }

    /// `hex` moved `amount` (0...1) of the way toward `other`.
    static func mix(_ hex: UInt32, with other: UInt32, amount: Double) -> UInt32 {
        let t = min(max(amount, 0), 1)
        func channel(_ shift: UInt32) -> UInt32 {
            let a = Double((hex >> shift) & 0xFF)
            let b = Double((other >> shift) & 0xFF)
            return UInt32((a + (b - a) * t).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    static func darker(_ hex: UInt32, by amount: Double) -> UInt32 {
        let keep = max(0.0, 1.0 - amount)
        let red = UInt32(Double((hex >> 16) & 0xFF) * keep)
        let green = UInt32(Double((hex >> 8) & 0xFF) * keep)
        let blue = UInt32(Double(hex & 0xFF) * keep)
        return (red << 16) | (green << 8) | blue
    }

    // Neon
    static let neonNight: UInt32 = 0x06061A
    static let neonPink: UInt32 = 0xFF4FD8
    static let neonCyan: UInt32 = 0x3EF2FF
    static let neonYellow: UInt32 = 0xFFE45C
    static let neonGreen: UInt32 = 0x6BFF8E
    static let neonViolet: UInt32 = 0x9B7BFF
    static let neonLabel: UInt32 = 0x8FA3C8
    static let neonText: UInt32 = 0xB9C6E4
}
