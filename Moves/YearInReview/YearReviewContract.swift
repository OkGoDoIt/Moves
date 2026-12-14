import Foundation

// The shared value types of the year in review. Everything the story frames and the
// question screens show is one of these; nothing here touches SwiftData or UIKit, so the
// whole feature can be built and tested from plain values.
//
// Three parts meet here:
//   Data/   reads the store, applies the person's answers and the confirmed flights, and
//           produces `YearReviewStats` and the `YearReviewQuestion`s worth asking.
//   Story/  draws the frames from a `YearReviewStats`.
//   Flow/   the entry point, the question screens, and the flight import.

/// A city counts toward the year only when stays there add up to this long. A drive
/// through, a lunch stop, or an airport transit does not make a city visited (Roger's rule).
enum YearReviewRules {
    static let minimumCityStay: TimeInterval = 16 * 3600
    /// A question is asked only when its answer can move a headline number by this much.
    static let minimumQuestionImpact = 0.05
    /// The most questions one year may ask.
    static let maximumQuestions = 5
    /// The hour and weekday frame is shown only when this share of ground time moving
    /// comes from trips whose way of travel is known.
    static let minimumRhythmCoverage = 0.6
}

// MARK: - Stats

/// Every number the story shows for one calendar year, after answers and confirmed flights.
struct YearReviewStats: Equatable, Sendable {
    var year: Int
    var builtAt: Date

    /// Days with at least 500 m of movement, flights included (same rule as Insights).
    var activeDays: Int
    var longestStreakDays: Int

    /// Ground travel: everything but flights, drift and "not a trip" answers left out.
    var groundMeters: Double
    var groundSeconds: TimeInterval
    /// Change against the same dates a year earlier; nil without a year to compare.
    var groundDeltaFraction: Double?
    /// Ground ways of travel, largest distance first. Never contains flights.
    var modes: [Mode]
    /// Ground distance and time whose way of travel is still unknown after the answers.
    var unidentifiedMeters: Double
    var unidentifiedSeconds: TimeInterval

    var air: Air
    var steps: Steps?

    /// Countries with at least one qualifying city or a stay of `minimumCityStay`, most days first.
    var countries: [Country]
    /// Every city with a stay this year, most hours first. `qualifies` applies the 16 hour rule.
    var cities: [City]

    /// Ground meters for January...December.
    var monthlyGroundMeters: [Double]
    /// Nil when too little of the year's travel is identified to say anything about hours.
    var rhythm: Rhythm?

    var confidence: Confidence

    /// Every other country the year passed through: a stay too short to count, or an
    /// airport a flight left from or landed at. These get a passport stamp, never a count.
    var transitCountries: [Transit] = []
    /// Walking and running distance by month, January...December, from the timeline.
    var footMonthlyMeters: [Double] = Array(repeating: 0, count: 12)
    /// Apple Health's own count of walking, when Moves may read it. Added by the flow after
    /// the stats are built; nil without access.
    var health: HealthYear?

    var totalMeters: Double { groundMeters + air.meters }

    struct Transit: Equatable, Sendable, Identifiable {
        /// ISO 3166-1 alpha-2, uppercase.
        var id: String
        var name: String
        /// Hours of stays there; 0 for a country seen only from its airport.
        var hours: Double
    }

    /// Steps and walking distance from Apple Health for the year.
    struct HealthYear: Equatable, Sendable {
        /// Walking and running meters, January...December.
        var monthlyMeters: [Double]
        var monthlySteps: [Double]
        var steps: Int
        var meters: Double
        /// Days with any steps recorded.
        var daysWithSteps: Int
        var bestDay: Date?
        var bestDaySteps: Int
    }
    var qualifyingCities: [City] { cities.filter(\.qualifies) }

    struct Mode: Equatable, Sendable, Identifiable {
        /// `TransportMode` raw value, or a custom key such as "motorbike" from an answer.
        var id: String
        /// Name to show; comes from `YearReviewCopy` for built-in modes, the answer otherwise.
        var label: String
        /// SF Symbol name.
        var symbol: String
        var meters: Double
        var seconds: TimeInterval
        /// Share of this mode's distance the person chose or confirmed, 0...1.
        var confirmedFraction: Double
    }

    struct Air: Equatable, Sendable {
        var meters: Double
        var seconds: TimeInterval
        var deltaFraction: Double?
        /// Flights counted, in order of departure.
        var flights: [Flight]
        /// True when every counted flight came from the confirmed ledger or a yes from the person.
        var isConfirmed: Bool
        /// Most flown pair of airports or cities, either direction.
        var topRoute: Route?
    }

    struct Flight: Equatable, Sendable, Identifiable {
        var id: String
        var departure: Date
        var arrival: Date?
        var from: Endpoint
        var to: Endpoint
        var meters: Double
        var flightNumber: String?
        var source: FlightSource
    }

    enum FlightSource: String, Codable, Sendable {
        /// From the imported ledger of confirmations.
        case ledger
        /// Found by Moves from speed and distance, and the person said yes.
        case confirmedByPerson
        /// Found by Moves and never checked.
        case inferred
    }

    struct Endpoint: Equatable, Sendable {
        /// IATA code when known ("SFO").
        var code: String?
        /// City or airport name to show.
        var name: String
        var latitude: Double
        var longitude: Double
        var countryCode: String?
    }

    struct Route: Equatable, Sendable {
        var from: Endpoint
        var to: Endpoint
        var count: Int
    }

    struct Steps: Equatable, Sendable {
        var count: Int
        var walkingMeters: Double
        /// First day of the year with a step count, when that is later than January 1.
        var since: Date?
    }

    struct Country: Equatable, Sendable, Identifiable {
        /// ISO 3166-1 alpha-2, uppercase.
        var id: String
        var name: String
        var days: Int
        var hours: Double
        /// Qualifying cities only.
        var cityCount: Int
        /// `days` over the days of the year so far, 0...1.
        var shareOfYear: Double
        /// "Asia", "North America"...; used to group the city grids.
        var region: String
    }

    struct City: Equatable, Sendable, Identifiable {
        /// `VisitGeography` city id.
        var id: String
        /// Name to show; the person's own name from the answers wins ("Saigon").
        var name: String
        var countryCode: String
        var hours: Double
        var days: Int
        var latitude: Double
        var longitude: Double
        /// Stays add up to `YearReviewRules.minimumCityStay` and the person has not hidden it.
        var qualifies: Bool
        /// `PHAsset` local identifiers of photos taken there this year, spread over the time
        /// spent there, at most `YearReviewTuning.photosPerCity`. Never from inside a
        /// privacy zone. The story ranks them by how they look (`YearReviewPhotoPicker`).
        var photoAssetIDs: [String]
    }

    struct Rhythm: Equatable, Sendable {
        /// Share of identified ground time moving per clock hour (24) and weekday (7, Sunday first).
        var hourShares: [Double]
        var weekdayShares: [Double]
        var busiestHour: Int
        var busiestWeekday: Int
        var quietestWeekday: Int
        /// Share of ground time these shares are built from, 0...1.
        var coverage: Double
    }

    struct Confidence: Equatable, Sendable {
        /// Share of ground distance with a known way of travel, 0...1.
        var identifiedGroundFraction: Double
        /// Flights Moves found that neither the ledger nor the person has confirmed.
        var uncheckedFlightCount: Int
        /// Ledger flights with no trip in the timeline (counted from the ledger).
        var ledgerOnlyFlightCount: Int
        var questionsAnswered: Int
        var questionsOpen: Int
    }
}

// MARK: - Questions

/// One thing to ask before the story is made. Built by the data layer, shown by the flow.
struct YearReviewQuestion: Equatable, Sendable, Identifiable {
    var id: String
    var kind: Kind
    /// Largest share of a headline number the answer can change, 0...1. Sorted by this.
    var impact: Double

    enum Kind: Equatable, Sendable {
        /// "Are these your flights?" One screen, every flight a row with a switch.
        case flights([FlightCandidate])
        /// "N trips in <place> at <speed> could not be identified. They were mostly..."
        case tripGroup(TripGroup)
        /// "N long, slow trips look like the phone drifting. Leave them out?"
        case drift(DriftGroup)
        /// "What do you call these places?" The top cities, names editable.
        case cityNames([CityName])
    }

    struct FlightCandidate: Equatable, Sendable, Identifiable {
        var id: String
        var flight: YearReviewStats.Flight
        /// What is counted when the person changes nothing.
        var countedByDefault: Bool
        /// Why this is being asked, already worded ("Not in your confirmations").
        var note: String?
    }

    struct TripGroup: Equatable, Sendable, Identifiable {
        var id: String
        /// Where: a country or city name.
        var placeName: String
        var countryCode: String?
        var tripCount: Int
        var meters: Double
        var seconds: TimeInterval
        /// Typical speed of the group in meters per second (median).
        var typicalSpeed: Double
        /// Up to three examples to help the person recognise the group.
        var examples: [Example]
        /// Answers offered, likeliest first.
        var options: [ModeOption]
    }

    struct Example: Equatable, Sendable, Identifiable {
        var id: UUID
        var start: Date
        var fromName: String?
        var toName: String?
        /// The towns the ends were in, for an end whose stop has no name of its own.
        var fromCity: String? = nil
        var toCity: String? = nil
        var meters: Double
        var seconds: TimeInterval
    }

    struct ModeOption: Equatable, Sendable, Identifiable, Codable {
        /// `TransportMode` raw value or a custom key ("motorbike", "bus", "taxi", "boat").
        var id: String
        var label: String
        var symbol: String
    }

    struct DriftGroup: Equatable, Sendable {
        var tripCount: Int
        var meters: Double
        var seconds: TimeInterval
        var examples: [Example]
    }

    struct CityName: Equatable, Sendable, Identifiable {
        var id: String
        var currentName: String
        var countryCode: String
        var hours: Double
    }
}

// MARK: - Answers

/// What the person told us for one year. Kept beside the timeline, never written into it,
/// so answering changes the story and nothing else.
struct YearReviewAnswers: Codable, Equatable, Sendable {
    var year: Int
    /// Flight candidate id → counted.
    var flights: [String: Bool] = [:]
    /// Trip group id → what those trips were.
    var tripGroups: [String: TripGroupAnswer] = [:]
    /// Nil until answered; true leaves drift out.
    var leavesOutDrift: Bool?
    /// City id → the person's name for it.
    var cityNames: [String: String] = [:]
    /// Cities the person took off the list by hand.
    var hiddenCityIDs: Set<String> = []
    /// Questions the person has seen and answered or skipped.
    var answeredQuestionIDs: Set<String> = []
    /// City id → the `PHAsset` the person chose for its polaroid. Optional so answers saved
    /// before it existed still read.
    var cityPhotos: [String: String]?

    init(year: Int) { self.year = year }

    enum TripGroupAnswer: Codable, Equatable, Sendable {
        case mode(YearReviewQuestion.ModeOption)
        /// Not real travel; left out of distance and time.
        case notTrips
        /// The person does not know; stays unidentified.
        case unsure
    }
}

// MARK: - Confirmed flights

/// One flight from outside Moves (an airline confirmation), imported as a ledger file.
/// The file format is the `flights` array of `travel-ledger-<year>.json`.
struct ConfirmedFlight: Codable, Equatable, Sendable, Identifiable {
    var date: String
    var flight: String?
    var airline: String?
    var from: String
    var to: String
    var departLocal: String?
    var arriveLocal: String?
    var status: String?

    var id: String { "\(date)|\(from)|\(to)|\(flight ?? "")" }

    enum CodingKeys: String, CodingKey {
        case date, flight, airline, from, to, status
        case departLocal = "depart_local"
        case arriveLocal = "arrive_local"
    }
}
