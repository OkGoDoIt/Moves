import Foundation

/// Everything the person can change about a flight video. The defaults are the neon night
/// globe, 9:16, every label on, one route at a time.
///
/// Saved as JSON in UserDefaults. Every field reads with a default, so a setting added
/// later never throws away the ones already chosen.
struct FlightFilmOptions: Codable, Equatable, Sendable {
    /// What the picture is about.
    enum Layout: String, Codable, CaseIterable, Identifiable, Sendable {
        /// The camera frames each flight, under the name of where it goes in large type.
        case routes
        /// The camera travels with the plane, over the numbers and the timeline of the year.
        case year
        var id: String { rawValue }
    }

    /// The globe, colors, and type together.
    enum Look: String, Codable, CaseIterable, Identifiable, Sendable {
        case neon, gold, daylight, atlas, mono
        var id: String { rawValue }
    }

    enum Shape: String, Codable, CaseIterable, Identifiable, Sendable {
        /// 9:16, 4:5, 1:1, and 16:9.
        case story, portrait, square, wide
        var id: String { rawValue }
    }

    enum RouteColor: String, Codable, CaseIterable, Identifiable, Sendable {
        /// What the look was drawn with.
        case look
        /// January to December, cyan to orange, on any look.
        case year
        case cyan, pink, gold, green, red, white
        var id: String { rawValue }
    }

    enum Pace: String, Codable, CaseIterable, Identifiable, Sendable {
        case relaxed, standard, quick
        var id: String { rawValue }

        var factor: Double {
            switch self {
            case .relaxed: return 1.35
            case .standard: return 1
            case .quick: return 0.7
            }
        }
    }

    /// The longest the video may run; a year with more flights than fit is sped up.
    enum LengthLimit: String, Codable, CaseIterable, Identifiable, Sendable {
        case none, seconds60, seconds30, seconds15
        var id: String { rawValue }

        var seconds: Double? {
            switch self {
            case .none: return nil
            case .seconds60: return 60
            case .seconds30: return 30
            case .seconds15: return 15
            }
        }
    }

    enum Camera: String, Codable, CaseIterable, Identifiable, Sendable {
        case follow, close, wide
        var id: String { rawValue }
    }

    enum PlaceNames: String, Codable, CaseIterable, Identifiable, Sendable {
        case city, code, both, none
        var id: String { rawValue }
    }

    /// What a layover or stopover is in the video.
    enum ShortStops: String, Codable, CaseIterable, Identifiable, Sendable {
        case hide
        /// Named as what it is; adds nothing to the countries.
        case label
        /// A visit like any other: its country counts, even where the year in review's own
        /// rule for a visit leaves it out.
        case visit
        var id: String { rawValue }
    }

    /// The list of places that grows as the year goes on.
    enum PlaceList: String, Codable, CaseIterable, Identifiable, Sendable {
        case none, countries, cities, both
        var id: String { rawValue }
        var hasCountries: Bool { self == .countries || self == .both }
        var hasCities: Bool { self == .cities || self == .both }
    }

    enum PlaceListSpot: String, Codable, CaseIterable, Identifiable, Sendable {
        case topLeft
        /// In lines above the numbers.
        case bottom
        var id: String { rawValue }
    }

    enum Quality: String, Codable, CaseIterable, Identifiable, Sendable {
        case hd, uhd
        var id: String { rawValue }
        /// Pixels per point of the 1080-wide design.
        var scale: Double { self == .hd ? 1 : 2 }
    }

    var layout: Layout = .routes
    var look: Look = .neon
    var shape: Shape = .story
    var routeColor: RouteColor = .look
    var pace: Pace = .standard
    var lengthLimit: LengthLimit = .none
    var camera: Camera = .follow
    var placeNames: PlaceNames = .city
    var quality: Quality = .hd
    var isSmooth = false

    var showsTitle = true
    /// Empty: the standard title.
    var title = ""
    var showsDate = true
    var showsDistance = true
    var showsCounts = true
    var showsYearBar = true
    var showsFlags = true
    var showsArrivalDates = true
    var shortStops: ShortStops = .label
    var placeList: PlaceList = .none
    var placeListSpot: PlaceListSpot = .topLeft
    var lightsUpCountries = true
    var showsMilestones = true
    var showsPlane = true
    var showsCityGlow = true
    /// A dotted line where the next flight leaves from somewhere else.
    var showsGroundGaps = true
    var showsFinale = true
    var showsCredit = true

    /// 1...12, by the local month of departure.
    var firstMonth = 1
    var lastMonth = 12
    /// `YearReviewStats.Flight` ids the person left out of the video. The year in review's
    /// own numbers are not touched.
    var excludedFlightIDs: Set<String> = []

    var framesPerSecond: Int { isSmooth ? 60 : 30 }

    init() {}

    private enum OlderKeys: String, CodingKey { case showsStopovers }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value {
            (try? values.decodeIfPresent(Value.self, forKey: key)) ?? fallback
        }
        // Settings saved up to build 122 have none, and open in the newer one.
        layout = read(.layout, .routes)
        look = read(.look, .neon)
        shape = read(.shape, .story)
        routeColor = read(.routeColor, .look)
        pace = read(.pace, .standard)
        lengthLimit = read(.lengthLimit, .none)
        camera = read(.camera, .follow)
        placeNames = read(.placeNames, .city)
        quality = read(.quality, .hd)
        isSmooth = read(.isSmooth, false)
        showsTitle = read(.showsTitle, true)
        title = read(.title, "")
        showsDate = read(.showsDate, true)
        showsDistance = read(.showsDistance, true)
        showsCounts = read(.showsCounts, true)
        showsYearBar = read(.showsYearBar, true)
        showsFlags = read(.showsFlags, true)
        showsArrivalDates = read(.showsArrivalDates, true)
        // Up to build 121 this was a switch: on named them, off hid them.
        let older = try? decoder.container(keyedBy: OlderKeys.self)
        let named = (try? older?.decodeIfPresent(Bool.self, forKey: .showsStopovers)) ?? true
        shortStops = read(.shortStops, named ? .label : .hide)
        placeList = read(.placeList, .none)
        placeListSpot = read(.placeListSpot, .topLeft)
        lightsUpCountries = read(.lightsUpCountries, true)
        showsMilestones = read(.showsMilestones, true)
        showsPlane = read(.showsPlane, true)
        showsCityGlow = read(.showsCityGlow, true)
        showsGroundGaps = read(.showsGroundGaps, true)
        showsFinale = read(.showsFinale, true)
        showsCredit = read(.showsCredit, true)
        firstMonth = min(max(read(.firstMonth, 1), 1), 12)
        lastMonth = min(max(read(.lastMonth, 12), firstMonth), 12)
        excludedFlightIDs = read(.excludedFlightIDs, [])
    }

    // MARK: Keeping them

    static let defaultsKey = "FlightFilmOptions"

    /// The style last used. The months are not kept: a video of spring would otherwise be
    /// what next year's opens with.
    static func load(from defaults: UserDefaults = .standard) -> FlightFilmOptions {
        guard let data = defaults.data(forKey: defaultsKey),
              var options = try? JSONDecoder().decode(FlightFilmOptions.self, from: data) else { return FlightFilmOptions() }
        options.firstMonth = 1
        options.lastMonth = 12
        return options
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
