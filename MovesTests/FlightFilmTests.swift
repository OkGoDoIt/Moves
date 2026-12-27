import AVFoundation
import UIKit
import XCTest
@testable import Moves

/// The flight video: its settings survive updates, the plan counts and times flights the
/// way the year in review does, and the file is the size and length it says.
final class FlightFilmTests: XCTestCase {
    private typealias Flight = YearReviewStats.Flight
    private typealias Endpoint = YearReviewStats.Endpoint

    // Invented trips between real airports.
    private let lisbon = Endpoint(code: "LIS", name: "Lisbon", latitude: 38.77, longitude: -9.13, countryCode: "PT")
    private let london = Endpoint(code: "LHR", name: "London", latitude: 51.47, longitude: -0.45, countryCode: "GB")
    private let tokyo = Endpoint(code: "HND", name: "Tokyo", latitude: 35.55, longitude: 139.78, countryCode: "JP")
    private let porto = Endpoint(code: "OPO", name: "Porto", latitude: 41.24, longitude: -8.68, countryCode: "PT")

    private func moment(_ text: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: text))
    }

    private func flight(_ id: String, _ from: Endpoint, _ to: Endpoint, _ departure: String, _ arrival: String) throws -> Flight {
        Flight(id: id, departure: try moment(departure), arrival: try moment(arrival), from: from, to: to,
               meters: YearReviewFormat.meters(from: from, to: to), flightNumber: nil, source: .ledger)
    }

    /// Lisbon to Tokyo through London, then home from another airport.
    private func trip() throws -> [Flight] {
        [
            try flight("a", lisbon, london, "2025-03-01T08:00:00Z", "2025-03-01T10:40:00Z"),
            try flight("b", london, tokyo, "2025-03-01T13:00:00Z", "2025-03-02T02:50:00Z"),
            try flight("c", tokyo, london, "2025-03-20T02:00:00Z", "2025-03-20T16:20:00Z"),
            try flight("d", london, porto, "2025-03-21T04:00:00Z", "2025-03-21T06:20:00Z"),
            try flight("e", lisbon, london, "2025-06-10T08:00:00Z", "2025-06-10T10:40:00Z"),
        ]
    }

    private func plan(_ change: (inout FlightFilmOptions) -> Void = { _ in }) throws -> FlightFilmPlan {
        var options = FlightFilmOptions()
        change(&options)
        return try XCTUnwrap(FlightFilmPlan(flights: trip(), year: 2025, options: options))
    }

    // MARK: Wording

    func testEveryKeyHasWordingAndTheFileHasNoOther() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "FlightFilmCopy", withExtension: "json"))
        let entries = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        XCTAssertEqual(Set(entries.keys), Set(FlightFilmCopyKey.allCases.map(\.rawValue)))
        XCTAssertEqual(FlightFilmCopyKey.allCases.filter { !YearReviewCopy.has($0.rawValue) }, [])
        XCTAssertEqual(FlightFilmCopyKey.counted(1, one: .flightsOne, other: .flightsOther), "1 flight")
        XCTAssertEqual(FlightFilmCopyKey.counted(3, one: .flightsOne, other: .flightsOther), "3 flights")
    }

    // MARK: Settings

    func testSettingsKeepWhatTheyKnowAndFillInTheRest() throws {
        let older = Data(#"{"look":"atlas","shape":"wide","showsPlane":false,"pace":"warp","lastMonth":40}"#.utf8)
        let options = try JSONDecoder().decode(FlightFilmOptions.self, from: older)
        XCTAssertEqual(options.look, .atlas)
        XCTAssertEqual(options.shape, .wide)
        XCTAssertFalse(options.showsPlane)
        XCTAssertEqual(options.pace, .standard, "A choice this version does not know falls back")
        XCTAssertEqual(options.lastMonth, 12)
        XCTAssertTrue(options.showsFinale)
    }

    func testSettingsRoundTripAndForgetTheMonths() throws {
        let name = "FlightFilmTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(FlightFilmOptions.load(from: defaults), FlightFilmOptions())
        var options = FlightFilmOptions()
        options.look = .gold
        options.title = "Our year"
        options.excludedFlightIDs = ["a"]
        options.firstMonth = 3
        options.lastMonth = 5
        options.save(to: defaults)
        let loaded = FlightFilmOptions.load(from: defaults)
        XCTAssertEqual(loaded.look, .gold)
        XCTAssertEqual(loaded.title, "Our year")
        XCTAssertEqual(loaded.excludedFlightIDs, ["a"])
        XCTAssertEqual(loaded.firstMonth, 1)
        XCTAssertEqual(loaded.lastMonth, 12)
    }

    // MARK: The plan

    func testStopsAreToldApartByHowLongTheyLast() throws {
        let legs = try plan().legs
        XCTAssertEqual(legs.map(\.kind), [.flight, .flight, .flight, .flight, .ground, .flight])
        XCTAssertEqual(legs[0].stop, .layover)
        XCTAssertEqual(legs[1].stop, .stay)
        XCTAssertEqual(legs[2].stop, .stopover)
        XCTAssertEqual(legs[4].meters, 0, "The way between two airports is not flown")
    }

    func testCountsMatchTheFlights() throws {
        let plan = try plan()
        let end = plan.readout(at: plan.duration)
        XCTAssertEqual(end.flights, 5)
        XCTAssertEqual(end.airports, 4)
        // Portugal, Japan, and the UK on the last trip; the layovers alone would not count it.
        XCTAssertEqual(end.countries, 3)
        XCTAssertEqual(end.meters, try trip().reduce(0) { $0 + $1.meters }, accuracy: 1)
        XCTAssertEqual(end.finale, 1)
        XCTAssertEqual(plan.readout(at: 0).flights, 0)
        XCTAssertEqual(plan.landings.map(\.countryCode), ["PT", "JP", "GB"])
    }

    func testALayoverCountsOnlyWhenItIsMadeAVisit() throws {
        // Lisbon, London for two hours, Tokyo, London overnight, Porto. The year in review
        // counts no visit to the UK.
        let flights = Array(try trip().dropLast())
        func film(_ stops: FlightFilmOptions.ShortStops, counted: Set<String> = ["PT", "JP"]) throws -> FlightFilmPlan {
            var options = FlightFilmOptions()
            options.shortStops = stops
            return try XCTUnwrap(FlightFilmPlan(flights: flights, year: 2025, countedCountries: counted, options: options))
        }
        for stops in [FlightFilmOptions.ShortStops.hide, .label] {
            let plan = try film(stops)
            XCTAssertEqual(plan.landings.map(\.countryCode), ["PT", "JP"], "\(stops)")
            XCTAssertEqual(plan.legs.map(\.isPassedThrough), [true, false, true, false])
            XCTAssertEqual(plan.readout(at: plan.duration).countries, 2)
        }
        let plan = try film(.visit)
        XCTAssertEqual(plan.landings.map(\.countryCode), ["PT", "GB", "JP"], "Counted once, from the first landing")
        XCTAssertEqual(plan.landings[1].time, plan.legs[0].end)
        XCTAssertFalse(plan.legs.contains { $0.isPassedThrough })
        XCTAssertEqual(plan.legs[0].stop, .layover, "Still known for what it is")
        XCTAssertGreaterThan(plan.legs[0].hold, try self.plan().legs[0].hold, "Rests like any arrival")
        XCTAssertEqual(plan.readout(at: plan.legs[0].start).countries, 1)
        XCTAssertEqual(plan.readout(at: plan.legs[0].end).countries, 2)
        XCTAssertEqual(plan.readout(at: plan.duration).countries, 3)
        XCTAssertEqual(plan.readout(at: plan.duration).airports, 4, "Every airport was counted already")
        // A stay the year in review leaves out stays out: only short stops get past it.
        XCTAssertEqual(try self.plan().landings.count, 3)
        XCTAssertEqual(try film(.visit, counted: ["PT"]).landings.map(\.countryCode), ["PT", "GB"])
    }

    // MARK: The list of places

    private func film(_ stats: YearReviewStats, counted: Set<String> = [], _ change: (inout FlightFilmOptions) -> Void) throws -> FlightFilmPlan {
        var options = FlightFilmOptions()
        change(&options)
        return try XCTUnwrap(FlightFilmPlan(flights: stats.air.flights, year: stats.year, countedCountries: counted, options: options))
    }

    func testThePlacesAreListedInOrderAndOnce() throws {
        XCTAssertEqual(try film(.sampleLayovers) { _ in }.listings, [], "Off until it is asked for")
        let cities = try film(.sampleLayovers) { $0.placeList = .cities }
        XCTAssertEqual(cities.listings.map(\.name), [
            // Tokyo by way of both its airports, Narita and Haneda, is one Tokyo.
            "Lisbon", "Mexico City", "Tokyo", "Sapporo", "Sydney", "Auckland", "London", "New York", "Montréal", "Cape Town",
        ])
        XCTAssertEqual(cities.listings.map(\.time), cities.listings.map(\.time).sorted())
        XCTAssertEqual(cities.listings[1].time, cities.legs[1].end)
        // London and New York were each reached and left through two airports.
        let visits = try film(.sampleLayovers) {
            $0.placeList = .both
            $0.shortStops = .visit
        }
        XCTAssertEqual(visits.listings.prefix(4).map(\.name), [YearReviewFormat.countryTitle(code: "PT"), "Lisbon",
                                                               YearReviewFormat.countryTitle(code: "ES"), "Madrid"])
        XCTAssertEqual(Set(visits.listings.map { "\($0.kind) \($0.name)" }).count, visits.listings.count)
        XCTAssertTrue(Set(["Istanbul", "Singapore", "Doha", "Paris"]).isSubset(of: visits.listings.map(\.name)))
    }

    /// The names on screen and the number under them are one count.
    func testAsManyCountriesAreListedAsCounted() throws {
        for stops in FlightFilmOptions.ShortStops.allCases {
            for counted in [Set<String>(), ["PT", "MX", "JP", "AU", "US"]] {
                for list in [FlightFilmOptions.PlaceList.countries, .both] {
                    let plan = try film(.sampleLayovers, counted: counted) {
                        $0.placeList = list
                        $0.shortStops = stops
                    }
                    let countries = plan.listings.filter { $0.kind == .country }
                    for step in 0...300 {
                        let time = plan.duration * Double(step) / 300
                        XCTAssertEqual(countries.filter { $0.time <= time }.count, plan.readout(at: time).countries, "\(stops) at \(time)")
                    }
                    let known = Set(countries.compactMap(\.countryCode))
                    XCTAssertTrue(plan.listings.allSatisfy { known.contains($0.countryCode ?? "") }, "No city outside a counted country")
                }
            }
        }
    }

    /// Every arrangement keeps to its room, shows the newest name, and accounts for the rest.
    func testTheListFitsHoweverLongTheYear() throws {
        for stats in [YearReviewStats.sampleLayovers, .sampleBusy] {
            for shape in FlightFilmOptions.Shape.allCases {
                for list in FlightFilmOptions.PlaceList.allCases where list != .none {
                    // Route by route has one spot for it.
                    for spot in FlightFilmOptions.PlaceListSpot.allCases + [nil] {
                        let plan = try film(stats) {
                            $0.layout = spot == nil ? .routes : .year
                            $0.shape = shape
                            $0.placeList = list
                            $0.placeListSpot = spot ?? .topLeft
                        }
                        let floor = plan.layout.wordsTop - 60
                        let names = try XCTUnwrap(FlightFilmPlaceList(plan: plan, floor: floor, moreText: { "+\($0)" }) { text, _, size in
                            Double(text.count) * size * 0.55
                        })
                        let what = "\(shape) \(list) \(spot.map { "\($0)" } ?? "routes")"
                        for arrangement in names.arrangements {
                            let joined = plan.listings.indices.filter { plan.listings[$0].time <= arrangement.time }
                            let shown = arrangement.spots.map(\.id).filter { $0 != FlightFilmPlaceList.more }
                            XCTAssertEqual(shown.count + arrangement.left, joined.count, what)
                            XCTAssertEqual(Set(shown).count, shown.count, what)
                            XCTAssertTrue(shown.contains(joined.last ?? -9), what)
                            XCTAssertGreaterThanOrEqual(arrangement.frame.minY, min(plan.layout.labelTop, 72), what)
                            XCTAssertLessThanOrEqual(arrangement.frame.maxY, floor + 0.01, what)
                            XCTAssertLessThanOrEqual(arrangement.frame.maxX, plan.layout.width - 60, what)
                            let places = arrangement.spots.map { "\(Int($0.x)) \(Int($0.y))" }
                            XCTAssertEqual(Set(places).count, places.count, "Two names in one place: \(what)")
                        }
                        // While the list changes, no two names can be read on top of each other.
                        for change in names.arrangements.dropFirst() {
                            for step in stride(from: 0.02, to: 0.5, by: 0.06) {
                                let seen = names.marks(at: change.time + step).filter { $0.opacity > 0.3 }.map(\.spot)
                                for (index, one) in seen.enumerated() {
                                    for other in seen[(index + 1)...] where abs(one.y - other.y) < 12 && abs(one.x - other.x) < 12 {
                                        XCTFail("\(one.text) over \(other.text): \(what)")
                                    }
                                }
                            }
                        }
                        if stats.air.flights.count < 30, spot == .topLeft { XCTAssertEqual(names.arrangements.last?.left, 0, what) }
                        XCTAssertEqual(names.marks(at: plan.duration).count, names.arrangements.last?.spots.count, what)
                    }
                }
            }
        }
    }

    func testTheListsSettingsAreRead() throws {
        let older = try JSONDecoder().decode(FlightFilmOptions.self, from: Data(#"{"look":"gold"}"#.utf8))
        XCTAssertEqual(older.placeList, .none)
        XCTAssertEqual(older.placeListSpot, .topLeft)
        let newer = try JSONDecoder().decode(FlightFilmOptions.self, from: Data(#"{"placeList":"both","placeListSpot":"bottom"}"#.utf8))
        XCTAssertEqual(newer.placeList, .both)
        XCTAssertEqual(newer.placeListSpot, .bottom)
    }

    func testTheOldLayoverSwitchIsRead() throws {
        func stops(_ json: String) throws -> FlightFilmOptions.ShortStops {
            try JSONDecoder().decode(FlightFilmOptions.self, from: Data(json.utf8)).shortStops
        }
        XCTAssertEqual(try stops("{}"), .label)
        XCTAssertEqual(try stops(#"{"showsStopovers":true}"#), .label)
        XCTAssertEqual(try stops(#"{"showsStopovers":false}"#), .hide)
        XCTAssertEqual(try stops(#"{"showsStopovers":false,"shortStops":"visit"}"#), .visit)
        var options = FlightFilmOptions()
        options.shortStops = .visit
        XCTAssertEqual(try JSONDecoder().decode(FlightFilmOptions.self, from: JSONEncoder().encode(options)), options)
    }

    func testNumbersOnlyGoUp() throws {
        let plan = try plan()
        var last = plan.readout(at: 0)
        for step in 1...400 {
            let next = plan.readout(at: plan.duration * Double(step) / 400)
            XCTAssertGreaterThanOrEqual(next.meters, last.meters)
            XCTAssertGreaterThanOrEqual(next.flights, last.flights)
            XCTAssertGreaterThanOrEqual(next.airports, last.airports)
            XCTAssertGreaterThanOrEqual(next.countries, last.countries)
            XCTAssertGreaterThanOrEqual(next.day, last.day - 0.001)
            last = next
        }
    }

    func testTheLongestLengthIsKept() throws {
        for limit in FlightFilmOptions.LengthLimit.allCases {
            for pace in FlightFilmOptions.Pace.allCases {
                for layout in FlightFilmOptions.Layout.allCases {
                    let plan = try film(.sample) {
                        $0.layout = layout
                        $0.lengthLimit = limit
                        $0.pace = pace
                    }
                    if let seconds = limit.seconds { XCTAssertLessThanOrEqual(plan.duration, seconds + 0.001) }
                    XCTAssertGreaterThan(plan.finaleStart, plan.opening)
                    for (leg, next) in zip(plan.legs, plan.legs.dropFirst()) {
                        XCTAssertGreaterThan(leg.end, leg.start)
                        XCTAssertGreaterThanOrEqual(next.start, leg.end)
                    }
                }
            }
        }
    }

    func testMonthsAndLeftOutFlights() throws {
        XCTAssertEqual(try plan { $0.firstMonth = 6 }.readout(at: 1_000).flights, 1)
        XCTAssertEqual(try plan { $0.excludedFlightIDs = ["b", "c"] }.readout(at: 1_000).flights, 3)
        var none = FlightFilmOptions()
        none.firstMonth = 8
        XCTAssertNil(FlightFilmPlan(flights: try trip(), year: 2025, options: none))
        XCTAssertNil(FlightFilmPlan(flights: [], year: 2025))
        // Turned off, the way between two airports only moves the camera.
        XCTAssertEqual(try plan { $0.showsGroundGaps = false }.legs[4].kind, .hidden)
    }

    func testAroundTheEarthComesUpWhenItIsFlown() throws {
        var flights: [Flight] = []
        for day in 1...5 {
            flights.append(try flight("out\(day)", lisbon, tokyo, "2025-0\(day)-01T08:00:00Z", "2025-0\(day)-01T22:00:00Z"))
            flights.append(try flight("back\(day)", tokyo, lisbon, "2025-0\(day)-20T08:00:00Z", "2025-0\(day)-20T22:00:00Z"))
        }
        let plan = try XCTUnwrap(FlightFilmPlan(flights: flights, year: 2025))
        XCTAssertEqual(plan.milestones.map(\.laps), Array(1...Int(plan.totalMeters / FlightFilmPlan.earthMeters)))
        for mark in plan.milestones {
            XCTAssertEqual(plan.readout(at: mark.time).meters, Double(mark.laps) * FlightFilmPlan.earthMeters, accuracy: 20_000)
            XCTAssertEqual(plan.readout(at: min(mark.time + 0.4, plan.finaleStart)).milestone?.laps, mark.laps)
        }
    }

    /// The plane stays in the picture, above the numbers, in every shape and camera.
    func testTheCameraKeepsThePlaneInView() throws {
        for shape in FlightFilmOptions.Shape.allCases {
            for camera in FlightFilmOptions.Camera.allCases {
                let plan = try plan {
                    $0.layout = .year
                    $0.shape = shape
                    $0.camera = camera
                }
                for leg in plan.legs where leg.kind == .flight {
                    for step in 0...20 {
                        let time = leg.start + (leg.end - leg.start) * Double(step) / 20
                        let view = plan.camera(at: time)
                        let spot = plan.point(on: leg, plan.progress(of: leg, at: time))
                        XCTAssertTrue(view.sees(spot), "\(shape) \(camera)")
                        let place = view.project(spot)
                        XCTAssertTrue((0...plan.layout.width).contains(place.x), "\(shape) \(camera) x \(place.x)")
                        let bottom = plan.layout.wordsAtSide ? plan.layout.height : plan.layout.wordsTop
                        XCTAssertTrue((0...bottom).contains(place.y), "\(shape) \(camera) y \(place.y)")
                    }
                }
            }
        }
    }

    // MARK: The two layouts

    /// Short hops, an ocean, the date line, a pole, layovers, and there-and-backs.
    private static let mixed = YearReviewSampleBuilder.itinerary([
        "9 OSL BGO", "13 BGO OSL", "27 OSL CDG+3 GRU", "41 GRU EZE", "48 EZE GIG", "55 GIG LIS+2 OSL", "83 OSL ARN", "86 ARN OSL",
        "104 OSL KEF", "109 KEF OSL", "128 OSL FRA+2 NRT", "139 HND SYD", "150 SYD AKL", "161 AKL SFO", "170 SFO YVR", "176 YVR FRA+2 OSL",
        "205 OSL TRD", "207 TRD OSL", "223 OSL ATH", "232 ATH OSL", "262 OSL DOH+3 CPT", "275 CPT DOH+4 OSL", "318 OSL BGO", "320 BGO OSL",
    ])

    func testSettingsFromBeforeTheLayoutsOpenRouteByRoute() throws {
        let older = try JSONDecoder().decode(FlightFilmOptions.self, from: Data(#"{"look":"gold","camera":"close","placeListSpot":"bottom"}"#.utf8))
        XCTAssertEqual(older.layout, .routes)
        XCTAssertEqual(older.look, .gold)
        XCTAssertEqual(older.camera, .close)
        var chosen = FlightFilmOptions()
        chosen.layout = .year
        XCTAssertEqual(try JSONDecoder().decode(FlightFilmOptions.self, from: JSONEncoder().encode(chosen)), chosen)
    }

    /// "Whole year" is the video of build 122 to the frame: these numbers are from its code.
    func testTheWholeYearIsTheVideoItWas() throws {
        struct Was {
            var stats: YearReviewStats
            var shape = FlightFilmOptions.Shape.story
            var pace = FlightFilmOptions.Pace.standard
            var limit = FlightFilmOptions.LengthLimit.none
            var finaleStart: Double
            var duration: Double
            /// The camera's place and distance at six moments.
            var cameras: [[Double]]
        }
        let films = [
            Was(stats: .sample, finaleStart: 30.81366, duration: 36.41366, cameras: [
                [3.74353, 2.91571, 1.61634, 4.01557], [1.27549, 0.14471, 1.05224, 0.69587], [1.27024, -0.19755, 0.71453, 0.50000],
                [1.33544, -0.32846, 1.16412, 0.84196], [4.44304, -0.33514, 3.55933, 4.70280], [4.46095, 0.78224, 3.55838, 4.75969]]),
            Was(stats: .sampleLayovers, finaleStart: 31.56203, duration: 37.16203, cameras: [
                [3.72266, 2.82959, 1.61466, 3.94996], [1.52983, -0.00866, 0.87715, 0.80260], [-1.10653, 0.10740, -1.16820, 0.64716],
                [1.10789, -1.37497, 1.21348, 1.19029], [4.40950, -0.28426, 3.51031, 4.64336], [4.39716, 1.07082, 3.56262, 4.75969]]),
            Was(stats: .sample, shape: .wide, pace: .quick, limit: .seconds30, finaleStart: 22.34956, duration: 27.94956, cameras: [
                [2.79290, 2.65821, 1.16413, 3.02861], [1.28371, -0.07831, 0.87676, 0.58907], [1.26517, -0.18139, 0.60071, 0.43900],
                [1.24182, 0.23472, 0.83018, 0.54298], [2.73734, -0.04035, 2.20796, 2.51706], [2.72267, 0.49334, 2.17105, 2.51706]]),
        ]
        for was in films {
            let plan = try film(was.stats) {
                $0.layout = .year
                $0.shape = was.shape
                $0.pace = was.pace
                $0.lengthLimit = was.limit
            }
            XCTAssertEqual(plan.headlines, [])
            XCTAssertEqual(plan.opening, 2.6, accuracy: 0.00001)
            XCTAssertEqual(plan.finaleStart, was.finaleStart, accuracy: 0.00002)
            XCTAssertEqual(plan.duration, was.duration, accuracy: 0.00002)
            for (part, camera) in zip([0.02, 0.2, 0.45, 0.7, 0.9, 0.99], was.cameras) {
                let view = plan.camera(at: plan.duration * part)
                for (now, before) in zip([view.position.x, view.position.y, view.position.z, view.distance], camera) {
                    XCTAssertEqual(now, before, accuracy: 0.00005, "\(was.shape) at \(part)")
                }
            }
        }
    }

    func testEachFlightHasTimeToBeRead() throws {
        let plan = try film(Self.mixed) { _ in }
        XCTAssertEqual(plan.headlines.count, 30)
        XCTAssertTrue((2.2...3.2).contains(plan.secondsPerFlight), "\(plan.secondsPerFlight)")
        XCTAssertTrue((75...95).contains(plan.duration), "\(plan.duration)")
        for headline in plan.headlines { XCTAssertGreaterThan(headline.end - headline.start, 1.8) }
        let quick = try film(Self.mixed) { $0.pace = .quick }
        let relaxed = try film(Self.mixed) { $0.pace = .relaxed }
        XCTAssertLessThan(quick.duration, plan.duration - 10)
        XCTAssertGreaterThan(relaxed.duration, plan.duration + 10)
    }

    /// The name of where a flight goes is there from take-off to landing, and never with another.
    func testHeadlinesNeverOverlap() throws {
        for stats in [Self.mixed, .sample, .sampleLayovers, .sampleBusy] {
            for limit in FlightFilmOptions.LengthLimit.allCases {
                for stops in FlightFilmOptions.ShortStops.allCases {
                    let plan = try film(stats) {
                        $0.lengthLimit = limit
                        $0.shortStops = stops
                    }
                    let what = "\(limit) \(stops)"
                    XCTAssertFalse(plan.headlines.isEmpty, what)
                    for (one, next) in zip(plan.headlines, plan.headlines.dropFirst()) {
                        XCTAssertLessThanOrEqual(one.end, next.start + 0.0001, what)
                        XCTAssertEqual(one.opacity(at: one.end), 0, accuracy: 0.0001, what)
                        XCTAssertEqual(next.opacity(at: next.start), 0, accuracy: 0.0001, what)
                    }
                    for headline in plan.headlines {
                        XCTAssertLessThanOrEqual(headline.end, plan.finaleStart + 0.0001, what)
                        XCTAssertGreaterThanOrEqual(headline.end - headline.start, min(FlightFilmPlan.shortestHeadline, plan.finaleStart - headline.start) - 0.001, what)
                        let first = plan.legs[headline.first]
                        let last = plan.legs[headline.last]
                        XCTAssertEqual(headline.to, last.to, what)
                        XCTAssertEqual(headline.opacity(at: (headline.start + headline.end) / 2), 1, accuracy: 0.0001, what)
                        // In a faster video a flight can be over before its name is all there.
                        if plan.secondsPerFlight >= 1 {
                            XCTAssertEqual(headline.opacity(at: (first.start + last.end) / 2), 1, accuracy: 0.0001, what)
                        }
                        XCTAssertGreaterThanOrEqual(headline.end, min(last.end, plan.finaleStart) - 0.0001, what)
                    }
                    // Every flight has one when there is time, but a hidden layover shares its trip's.
                    if limit == .none {
                        let hidden = stops == .hide ? plan.legs.filter { $0.kind == .flight && $0.stop.isShort }.count : 0
                        XCTAssertEqual(plan.headlines.count, stats.air.flights.count - hidden, what)
                    }
                }
            }
        }
    }

    /// Both ends of a flight that fits are in the part of the picture the words leave free.
    func testBothAirportsAreInTheClearPart() throws {
        for shape in FlightFilmOptions.Shape.allCases {
            for list in [FlightFilmOptions.PlaceList.none, .both] {
                let plan = try film(Self.mixed) {
                    $0.shape = shape
                    $0.placeList = list
                }
                // The camera moves in a little during a flight, and has begun to leave at its end.
                let clear = FlightFilmRouteLayout.make(plan.options).clear.insetBy(dx: -46, dy: -46)
                for (index, leg) in plan.legs.enumerated() where leg.kind == .flight && leg.angle < 1 {
                    for part in [0.75, 1] {
                        let view = plan.camera(at: leg.start + (leg.end - leg.start) * part)
                        for end in [leg.from, leg.to] {
                            XCTAssertTrue(view.sees(plan.places[end].point * 1.001))
                            let place = view.project(plan.places[end].point)
                            XCTAssertTrue(clear.contains(CGPoint(x: place.x, y: place.y)), "\(shape) \(list) leg \(index) \(plan.places[end].name) \(place)")
                        }
                    }
                }
            }
        }
    }

    /// No camera move is too fast to follow.
    func testTheCameraIsCalm() throws {
        for camera in FlightFilmOptions.Camera.allCases {
            for shape in FlightFilmOptions.Shape.allCases {
                let plan = try film(Self.mixed) {
                    $0.camera = camera
                    $0.shape = shape
                }
                let step = 1.0 / 30
                var zoom = 0.0
                var ground = 0.0
                for time in stride(from: plan.opening, to: plan.finaleStart - 0.3, by: step) {
                    let view = plan.camera(at: time)
                    let next = plan.camera(at: time + step)
                    zoom = max(zoom, abs(log2(next.distance / view.distance)) / step)
                    let below = FlightFilmMath.normalized(view.position)
                    let was = view.project(below)
                    let now = next.project(below)
                    ground = max(ground, hypot(now.x - was.x, now.y - was.y) / step)
                }
                XCTAssertLessThan(zoom, FlightFilmFraming.fastestZoom * 1.3, "\(camera) \(shape)")
                XCTAssertLessThan(ground, plan.layout.width * 1.75, "\(camera) \(shape)")
            }
        }
    }

    func testAFarApartPairOfPointsStillHasARouteBetween() {
        let a = FlightFilmMath.point(latitude: 10, longitude: 20)
        let middle = FlightFilmMath.slerp(a, a * -1, 0.5)
        XCTAssertEqual(FlightFilmMath.length(middle), 1, accuracy: 0.001)
        XCTAssertEqual(FlightFilmMath.angle(a, middle), .pi / 2, accuracy: 0.001)
    }

    // MARK: The picture and the file

    private func scene(_ options: FlightFilmOptions, stats: YearReviewStats = .sample, units: YearReviewUnits = .miles) throws -> FlightFilmScene {
        let plan = try XCTUnwrap(FlightFilmPlan(flights: stats.air.flights, year: stats.year,
                                                countedCountries: Set(stats.countries.map(\.id)), options: options))
        let polygons = OfflineVisitGeography.resolver?.polygonsByCountry() ?? [:]
        let outlines = Dictionary(uniqueKeysWithValues: Set(plan.landings.map(\.countryCode)).map {
            ($0, FlightFilmLines.outline(polygons: polygons[$0] ?? []))
        })
        return FlightFilmScene(plan: plan, units: units, outlines: outlines)
    }

    /// The shader and the painter read these in the same layout the buffers have.
    func testSegmentsAreFourVectors() {
        XCTAssertEqual(MemoryLayout<FlightFilmSegment>.stride, 64)
    }

    func testAFrameDrawsInEveryLook() throws {
        for look in FlightFilmOptions.Look.allCases {
            var options = FlightFilmOptions()
            options.look = look
            let scene = try scene(options)
            let renderer = try FlightFilmRenderer(plan: scene.plan, units: scene.units, outlines: scene.outlines,
                                                  scale: 0.25, graphics: FlightFilmGraphics.shared())
            let image = try renderer.image(at: scene.plan.duration * 0.5)
            XCTAssertEqual(image.width, 270)
            XCTAssertEqual(image.height, 480)
            XCTAssertGreaterThan(Self.spread(of: image), 20, "\(look) is a flat color")
        }
    }

    /// The difference between the darkest and brightest of a coarse grid of pixels.
    private static func spread(of image: CGImage) -> Int {
        guard let data = image.dataProvider?.data as Data? else { return 0 }
        let values = stride(from: 0, to: data.count - 4, by: 4 * 97).map { Int(data[$0 + 1]) }
        return (values.max() ?? 0) - (values.min() ?? 0)
    }

    func testTheFileIsAsLongAndLargeAsItSays() async throws {
        var options = FlightFilmOptions()
        options.shape = .square
        options.lengthLimit = .seconds15
        let scene = try scene(options)
        let url = try await FlightFilmExporter.makeVideo(of: scene, name: "flight-video-test")
        defer { try? FileManager.default.removeItem(at: url) }
        let asset = AVURLAsset(url: url)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds, scene.plan.duration, accuracy: 0.1)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1080))
    }

    func testStoppingAnExportLeavesNoFile() async throws {
        let scene = try scene(FlightFilmOptions())
        let task = Task { try await FlightFilmExporter.makeVideo(of: scene, name: "flight-video-stopped") }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("The export went on")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        let left = FileManager.default.temporaryDirectory.appendingPathComponent("FlightVideo/flight-video-stopped.mp4")
        XCTAssertFalse(FileManager.default.fileExists(atPath: left.path))
    }

    @MainActor
    private func openModel() async throws -> FlightFilmModel {
        var options = FlightFilmOptions()
        options.shape = .square
        options.lengthLimit = .seconds15
        let model = FlightFilmModel(stats: .sample, options: options, units: .miles, isPlaying: false)
        model.setVisible(true)
        try await wait(for: "the preview") { model.state == .ready }
        return model
    }

    @MainActor
    private func wait(for what: String, until isTrue: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(90)
        while !isTrue() {
            guard ContinuousClock.now < limit else { return XCTFail("Waited too long for \(what)") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Leaving Moves stops an export; coming back starts it over, however soon that is.
    @MainActor
    func testAnExportCutOffByLeavingIsMadeOnReturn() async throws {
        let model = try await openModel()
        defer { model.close() }
        model.startExport()
        try await wait(for: "the first frames") { model.exportProgress > 0 }
        model.setVisible(false)
        model.setVisible(true)
        XCTAssertEqual(model.export, .running)
        try await wait(for: "the video") { model.export != .running }
        XCTAssertEqual(model.export, .none)
        let file = try XCTUnwrap(model.finishedVideo)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        model.removeFinishedVideo()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    /// Sharing right after a change once made the video of the settings before it.
    @MainActor
    func testAVideoSharedRightAfterAChangeHasTheChange() async throws {
        let kept = FlightFilmOptions.load()
        defer { kept.save() }
        let model = try await openModel()
        defer { model.close() }
        model.options.shape = .wide
        model.startExport()
        XCTAssertEqual(model.export, .running)
        try await wait(for: "the video") { model.export != .running }
        let file = try XCTUnwrap(model.finishedVideo)
        defer { model.removeFinishedVideo() }
        let tracks = try await AVURLAsset(url: file).loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1920, height: 1080))
    }

    /// The ending is held still while its settings change; the next switch must not look dead.
    @MainActor
    func testThePreviewPlaysOnAfterTheEndingWasShown() async throws {
        let kept = FlightFilmOptions.load()
        defer { kept.save() }
        let model = try await openModel()
        defer { model.close() }
        model.togglePlay()
        XCTAssertTrue(model.isPlaying)
        model.options.showsCredit.toggle()
        XCTAssertFalse(model.isPlaying)
        model.options.showsPlane.toggle()
        XCTAssertTrue(model.isPlaying)
        model.togglePlay()
        model.options.showsCredit.toggle()
        model.options.showsPlane.toggle()
        XCTAssertFalse(model.isPlaying, "The person had paused it")
    }

    @MainActor
    func testACancelledExportStaysCancelled() async throws {
        let model = try await openModel()
        defer { model.close() }
        model.startExport()
        try await wait(for: "the first frames") { model.exportProgress > 0 }
        model.setVisible(false)
        model.cancelExport()
        model.setVisible(true)
        try await wait(for: "the stop") { model.export != .running }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(model.export, .none)
        XCTAssertNil(model.finishedVideo)
    }

    /// Opt-in: stills of every look and shape, and the default video, from the invented
    /// sample year. `TEST_RUNNER_FLIGHT_FILM_RENDER_DIR=<folder> xcodebuild test …`
    func testRenderStillsToFolder() async throws {
        guard let folder = ProcessInfo.processInfo.environment["FLIGHT_FILM_RENDER_DIR"], !folder.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_FLIGHT_FILM_RENDER_DIR to draw the stills")
        }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func write(_ name: String, _ scene: FlightFilmScene, _ moments: [(String, Double)]) throws {
            let renderer = try FlightFilmRenderer(plan: scene.plan, units: scene.units, outlines: scene.outlines,
                                                  scale: 1, graphics: FlightFilmGraphics.shared())
            for (label, time) in moments {
                let image = UIImage(cgImage: try renderer.image(at: time))
                let data = try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
                try data.write(to: directory.appendingPathComponent("\(name)-\(label).jpg"))
            }
        }
        func moments(_ plan: FlightFilmPlan) -> [(String, Double)] {
            let long = plan.legs.filter { $0.kind == .flight }.max { $0.angle < $1.angle } ?? plan.legs[0]
            return [("1title", plan.opening * 0.4), ("2flying", (long.start + long.end) / 2), ("3landed", long.end + long.hold * 0.5),
                    ("4end", plan.duration - 0.1)]
        }
        for shape in FlightFilmOptions.Shape.allCases {
            for look in FlightFilmOptions.Look.allCases {
                var options = FlightFilmOptions()
                options.look = look
                options.shape = shape
                let scene = try scene(options)
                try write("\(shape.rawValue)-\(look.rawValue)", scene, moments(scene.plan))
            }
        }
        var sparse = FlightFilmOptions()
        sparse.showsDate = false
        sparse.showsCounts = false
        sparse.showsMilestones = false
        sparse.showsYearBar = false
        sparse.placeNames = .both
        sparse.title = "Two of us around the world"
        let few = try scene(sparse)
        try write("option-fewrows", few, moments(few.plan))
        let both = try scene(FlightFilmOptions(), units: .both(first: .miles))
        try write("option-bothunits", both, moments(both.plan))
        // The list of places: early, in the middle, and at the end.
        func along(_ plan: FlightFilmPlan) -> [(String, Double)] {
            [0.14, 0.5, 0.86].enumerated().map { ("\($0.offset + 1)", plan.opening + (plan.finaleStart - plan.opening) * $0.element) }
                + [("4end", plan.duration - 0.1)]
        }
        func list(_ name: String, _ stats: YearReviewStats, _ change: (inout FlightFilmOptions) -> Void) throws {
            var options = FlightFilmOptions()
            options.placeList = .both
            change(&options)
            let scene = try scene(options, stats: stats)
            try write("list-\(name)", scene, along(scene.plan))
        }
        for shape in FlightFilmOptions.Shape.allCases {
            for spot in FlightFilmOptions.PlaceListSpot.allCases {
                try list("\(shape.rawValue)-\(spot.rawValue)", .sampleLayovers) { $0.shape = shape; $0.placeListSpot = spot }
                try list("busy-\(shape.rawValue)-\(spot.rawValue)", .sampleBusy) { $0.shape = shape; $0.placeListSpot = spot }
            }
        }
        for look in FlightFilmOptions.Look.allCases {
            try list("look-\(look.rawValue)", .sampleLayovers) { $0.look = look }
            try list("look-\(look.rawValue)-bottom", .sampleLayovers) { $0.look = look; $0.placeListSpot = .bottom; $0.placeList = .cities }
        }
        try list("countries", .sampleLayovers) { $0.placeList = .countries; $0.shortStops = .visit }
        try list("nolabels", .sampleLayovers) { $0.placeNames = .none; $0.showsFlags = false }
        try list("longnames", .sampleLongNames) { _ in }
        for stops in FlightFilmOptions.ShortStops.allCases {
            var options = FlightFilmOptions()
            options.shortStops = stops
            let scene = try scene(options, stats: .sampleLayovers)
            let madrid = scene.plan.legs[0]
            try write("stops-\(stops.rawValue)", scene, [("landed", madrid.end + madrid.hold * 0.6), ("end", scene.plan.duration - 0.1)])
        }
        let names = try? scene(FlightFilmOptions(), stats: .sampleLongNames)
        if let names { try write("option-longnames", names, moments(names.plan)) }

        let standard = try scene(FlightFilmOptions())
        let video = try await FlightFilmExporter.makeVideo(of: standard, name: "sample")
        let target = directory.appendingPathComponent("sample.mp4")
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: video, to: target)
    }
}
