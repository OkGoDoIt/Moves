import Foundation

/// A color as the video draws it: 0...1, no color management, the way the design was made.
struct FlightFilmColor: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha = 1.0

    init(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(hex: UInt32, alpha: Double = 1) {
        self.init(Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255, alpha)
    }

    func opacity(_ value: Double) -> FlightFilmColor {
        FlightFilmColor(red, green, blue, alpha * value)
    }

    func mixed(with other: FlightFilmColor, _ part: Double) -> FlightFilmColor {
        FlightFilmColor(FlightFilmMath.mix(red, other.red, part), FlightFilmMath.mix(green, other.green, part),
                        FlightFilmMath.mix(blue, other.blue, part), FlightFilmMath.mix(alpha, other.alpha, part))
    }

    static let white = FlightFilmColor(1, 1, 1)
}

/// One look: how the globe is shaded, how lines and words are drawn, and in which type.
struct FlightFilmStyle: Equatable, Sendable {
    enum Ground: Equatable, Sendable {
        /// Black Marble: dark land, city lights.
        case night
        /// Blue Marble as photographed.
        case day
        /// Blue Marble redrawn as a printed map.
        case paper
    }

    /// PostScript names of the year in review's own fonts, and how much each is enlarged to
    /// sit at the size of the others.
    struct Face: Equatable, Sendable {
        var bold: String
        var regular: String
        var scale: Double
        var usesCapitals = true

        static let grotesk = Face(bold: "SpaceGrotesk-Bold", regular: "SpaceGrotesk-Medium", scale: 1)
        static let marker = Face(bold: "PermanentMarker-Regular", regular: "PermanentMarker-Regular", scale: 1, usesCapitals: false)
        static let condensed = Face(bold: "BarlowCondensed-ExtraBold", regular: "BarlowCondensed-ExtraBold", scale: 1.12)
        static let hand = Face(bold: "Caveat-Bold", regular: "Caveat-Bold", scale: 1.28)
    }

    // The globe.
    var ground: Ground
    var ocean: FlightFilmColor
    var land: FlightFilmColor
    /// Added where the land is brighter in the picture: snow, sand, mountains.
    var relief: FlightFilmColor
    var cityLight: FlightFilmColor
    var cityStrength: Double
    var cityGlow: Double
    var atmosphere: FlightFilmColor
    var atmosphereInside: Double
    var atmosphereOutside: Double
    var halo: FlightFilmColor
    var space: FlightFilmColor
    var stars: Double
    /// How much darker the globe is toward its edge.
    var edgeShade: Double
    var coast: FlightFilmColor
    var coastStrength: Double

    // Lines.
    /// January to December; one color twice for a look with a single route color.
    var routes: [FlightFilmColor]
    var routeCore: FlightFilmColor
    /// Brightness of the glow around lines; the glow's own color when it is a shade.
    var glow: Double
    var glowShade: FlightFilmColor?
    var isGlowLight: Bool
    var isDashed: Bool
    var routeWidth: Double
    var home: FlightFilmColor
    var abroad: FlightFilmColor

    // Words.
    var ink: FlightFilmColor
    var accent: FlightFilmColor
    var shade: FlightFilmColor
    var pill: FlightFilmColor
    var pillText: FlightFilmColor
    var pillEdge: FlightFilmColor
    var pillNote: FlightFilmColor
    var dot: FlightFilmColor
    var dotEdge: FlightFilmColor
    var plane: FlightFilmColor
    var planeShade: FlightFilmColor
    var planeStripe: FlightFilmColor
    var titleFace: Face
    var numberFace: Face
    var textFace: Face
    var pillFace: Face

    /// The route color at a day of the year.
    func route(at day: Double, of days: Double) -> FlightFilmColor {
        guard routes.count > 1 else { return routes.first ?? .white }
        let place = FlightFilmMath.clamp(day / max(days, 1)) * Double(routes.count - 1)
        let index = min(Int(place), routes.count - 2)
        return routes[index].mixed(with: routes[index + 1], place - Double(index))
    }

    static let yearColors: [FlightFilmColor] = [
        FlightFilmColor(hex: 0x46EBFF), FlightFilmColor(hex: 0x7882FF), FlightFilmColor(hex: 0xFF4BC8), FlightFilmColor(hex: 0xFFAA5A),
    ]

    static func make(_ options: FlightFilmOptions) -> FlightFilmStyle {
        var style = base(options.look)
        if !options.showsCityGlow {
            style.cityStrength = 0
            style.cityGlow = 0
        }
        guard let colors = routeColors(options.routeColor, look: options.look) else { return style }
        style.routes = colors
        if !style.isGlowLight, colors.count == 1 { style.routeCore = colors[0] }
        return style
    }

    /// Nil: the look's own.
    private static func routeColors(_ choice: FlightFilmOptions.RouteColor, look: FlightFilmOptions.Look) -> [FlightFilmColor]? {
        // On paper a light line would vanish, so each color is an ink there.
        let isInk = look == .atlas
        switch choice {
        case .look: return nil
        case .year:
            return isInk
                ? [0x1C7FA6, 0x4A4FB5, 0xB82C86, 0xCC6A1C].map { FlightFilmColor(hex: $0) }
                : yearColors
        case .cyan: return [FlightFilmColor(hex: isInk ? 0x1C7FA6 : 0x46EBFF)]
        case .pink: return [FlightFilmColor(hex: isInk ? 0xB82C86 : 0xFF4BC8)]
        case .gold: return [FlightFilmColor(hex: isInk ? 0xB07A1E : 0xFFC46E)]
        case .green: return [FlightFilmColor(hex: isInk ? 0x2F7D4A : 0x6BFF8E)]
        case .red: return [FlightFilmColor(hex: isInk ? 0xC63E30 : 0xFF5A4A)]
        case .white: return [FlightFilmColor(hex: isInk ? 0x1F1C17 : 0xFFFFFF)]
        }
    }

    static func base(_ look: FlightFilmOptions.Look) -> FlightFilmStyle {
        switch look {
        case .neon: return neon
        case .gold: return gold
        case .daylight: return daylight
        case .atlas: return atlas
        case .mono: return mono
        }
    }

    private static let clear = FlightFilmColor(0, 0, 0, 0)
    private static let black = FlightFilmColor(0, 0, 0)

    private static let neon = FlightFilmStyle(
        ground: .night,
        ocean: FlightFilmColor(0.016, 0.022, 0.085), land: FlightFilmColor(0.075, 0.07, 0.215),
        relief: FlightFilmColor(0.42, 0.42, 0.95), cityLight: FlightFilmColor(1, 0.74, 0.42), cityStrength: 1, cityGlow: 1,
        atmosphere: FlightFilmColor(0.22, 0.38, 1), atmosphereInside: 0.75, atmosphereOutside: 0.62,
        halo: FlightFilmColor(0.35, 0.2, 0.9), space: FlightFilmColor(0.008, 0.008, 0.028), stars: 1, edgeShade: 0.45,
        coast: black, coastStrength: 0,
        routes: yearColors, routeCore: .white, glow: 1, glowShade: nil, isGlowLight: true, isDashed: false, routeWidth: 3.4,
        home: FlightFilmColor(hex: 0x46EBFF), abroad: FlightFilmColor(hex: 0x968CFF),
        ink: .white, accent: FlightFilmColor(hex: 0xFFD9A0), shade: FlightFilmColor(hex: 0x040414, alpha: 0.8),
        pill: FlightFilmColor(hex: 0x0A0A22, alpha: 0.78), pillText: .white, pillEdge: FlightFilmColor(hex: 0x96A0FF, alpha: 0.38),
        pillNote: FlightFilmColor(hex: 0xFFD9A0), dot: .white, dotEdge: FlightFilmColor(hex: 0x12123A),
        plane: FlightFilmColor(hex: 0xF4F5FF), planeShade: FlightFilmColor(hex: 0x9AA1CC), planeStripe: FlightFilmColor(hex: 0xFF4BC8),
        titleFace: .grotesk, numberFace: .grotesk, textFace: .grotesk, pillFace: .grotesk)

    private static let gold: FlightFilmStyle = {
        var style = neon
        style.ocean = FlightFilmColor(0.008, 0.018, 0.07)
        style.land = FlightFilmColor(0.05, 0.06, 0.19)
        style.relief = FlightFilmColor(0.35, 0.4, 1.05)
        style.cityLight = FlightFilmColor(1, 0.72, 0.36)
        style.cityStrength = 1.15
        style.cityGlow = 1.2
        style.atmosphere = FlightFilmColor(0.16, 0.32, 0.95)
        style.atmosphereInside = 0.6
        style.atmosphereOutside = 0.4
        style.halo = FlightFilmColor(0.1, 0.15, 0.6)
        style.space = FlightFilmColor(0.004, 0.005, 0.016)
        style.routes = [FlightFilmColor(hex: 0xFFC46E)]
        style.routeCore = FlightFilmColor(hex: 0xFFF8E8)
        style.glow = 0.75
        style.home = FlightFilmColor(hex: 0xF3C77E)
        style.abroad = FlightFilmColor(hex: 0xF3C77E)
        style.ink = FlightFilmColor(hex: 0xFFF3DC)
        style.accent = FlightFilmColor(hex: 0xF3C77E)
        style.shade = FlightFilmColor(hex: 0x030512, alpha: 0.78)
        style.pill = FlightFilmColor(hex: 0x090E28, alpha: 0.74)
        style.pillEdge = FlightFilmColor(hex: 0xFFD696, alpha: 0.3)
        style.pillNote = FlightFilmColor(hex: 0xF3C77E)
        style.dotEdge = FlightFilmColor(hex: 0x3A2A12)
        style.plane = FlightFilmColor(hex: 0xFBFBFF)
        style.planeShade = FlightFilmColor(hex: 0xA7ABC4)
        style.planeStripe = FlightFilmColor(hex: 0xC9A25C)
        return style
    }()

    private static let daylight: FlightFilmStyle = {
        var style = neon
        style.ground = .day
        style.atmosphere = FlightFilmColor(0.45, 0.72, 1)
        style.atmosphereInside = 0.95
        style.atmosphereOutside = 0.75
        style.halo = FlightFilmColor(0.25, 0.5, 1)
        style.space = FlightFilmColor(0.012, 0.03, 0.085)
        style.stars = 0.6
        style.edgeShade = 0.5
        style.routes = [.white]
        style.glow = 0.55
        style.glowShade = FlightFilmColor(hex: 0x081A40)
        style.isGlowLight = false
        style.routeWidth = 4.4
        style.home = FlightFilmColor(hex: 0xFFD35C)
        style.abroad = FlightFilmColor(hex: 0xFFD35C)
        style.accent = FlightFilmColor(hex: 0xFFD35C)
        style.shade = FlightFilmColor(hex: 0x05122C, alpha: 0.74)
        style.pill = FlightFilmColor(1, 1, 1, 0.94)
        style.pillText = FlightFilmColor(hex: 0x0D2247)
        style.pillEdge = FlightFilmColor(hex: 0x0D2247, alpha: 0.12)
        style.pillNote = FlightFilmColor(hex: 0xD0463B)
        style.dotEdge = FlightFilmColor(hex: 0x0D2247)
        style.plane = .white
        style.planeShade = FlightFilmColor(hex: 0xB9C3D6)
        style.planeStripe = FlightFilmColor(hex: 0xE2493D)
        return style
    }()

    private static let atlas: FlightFilmStyle = {
        let red = FlightFilmColor(hex: 0xC63E30)
        let brown = FlightFilmColor(hex: 0x1F1C17)
        var style = neon
        style.ground = .paper
        style.ocean = FlightFilmColor(hex: 0xCFDCD6)
        style.land = FlightFilmColor(hex: 0xA8BD8C)
        style.atmosphere = FlightFilmColor(hex: 0xB9A988)
        style.atmosphereInside = 0.35
        style.atmosphereOutside = 0
        style.halo = black
        style.space = FlightFilmColor(hex: 0xEFE4CC)
        style.stars = 0
        style.edgeShade = 0.18
        style.coast = FlightFilmColor(hex: 0x5C5A44)
        style.coastStrength = 0.8
        style.routes = [red]
        style.routeCore = red
        style.glow = 0
        style.isGlowLight = false
        style.isDashed = true
        style.routeWidth = 4.4
        style.home = red
        style.abroad = FlightFilmColor(hex: 0x2F5C8A)
        style.ink = brown
        style.accent = red
        style.shade = FlightFilmColor(hex: 0xEFE4CC, alpha: 0.95)
        style.pill = FlightFilmColor(hex: 0xFDF8EC, alpha: 0.97)
        style.pillText = brown
        style.pillEdge = brown.opacity(0.28)
        style.pillNote = red
        style.dot = red
        style.dotEdge = FlightFilmColor(hex: 0xFDF8EC)
        style.plane = FlightFilmColor(hex: 0x2A2620)
        style.planeShade = FlightFilmColor(hex: 0x2A2620)
        style.planeStripe = red
        style.titleFace = .marker
        style.numberFace = .condensed
        style.textFace = .hand
        style.pillFace = .condensed
        return style
    }()

    private static let mono: FlightFilmStyle = {
        let orange = FlightFilmColor(hex: 0xFF5A36)
        var style = neon
        style.ocean = FlightFilmColor(0.012, 0.012, 0.013)
        style.land = FlightFilmColor(0.075, 0.075, 0.08)
        style.relief = FlightFilmColor(0.5, 0.5, 0.5)
        style.cityLight = .white
        style.cityStrength = 0.75
        style.cityGlow = 0.5
        style.atmosphere = FlightFilmColor(0.6, 0.62, 0.66)
        style.atmosphereInside = 0.5
        style.atmosphereOutside = 0.22
        style.halo = FlightFilmColor(0.1, 0.1, 0.1)
        style.space = FlightFilmColor(0.006, 0.006, 0.007)
        style.stars = 0.8
        style.edgeShade = 0.4
        style.routes = [.white]
        style.glow = 0.35
        style.home = FlightFilmColor(hex: 0xD2D2D7)
        style.abroad = FlightFilmColor(hex: 0xD2D2D7)
        style.accent = orange
        style.shade = FlightFilmColor(hex: 0x040404, alpha: 0.8)
        style.pill = FlightFilmColor(hex: 0x0E0E0E, alpha: 0.85)
        style.pillEdge = FlightFilmColor(1, 1, 1, 0.28)
        style.pillNote = orange
        style.dotEdge = FlightFilmColor(hex: 0x111111)
        style.plane = .white
        style.planeShade = FlightFilmColor(hex: 0x9A9A9E)
        style.planeStripe = orange
        return style
    }()
}
