import Foundation

/// The whole video worked out ahead of time: the places, the legs between them, when each
/// starts and lands, where the camera is, and what the numbers say. A frame is a pure
/// function of the plan and a moment, so the preview, the scrubber, and the file agree.
///
/// Privacy: built from the airports and dates in `YearReviewStats.air` only. No recorded
/// route, stay, or address reaches it.
struct FlightFilmPlan: Sendable {
    struct Place: Equatable, Sendable {
        var key: String
        var name: String
        var code: String?
        var countryCode: String?
        var point: FlightFilmVector
    }

    struct Leg: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case flight
            /// Between two flights that do not meet: drawn dotted along the ground.
            case ground
            /// The same, when it is not to be drawn: only the camera moves.
            case hidden
        }

        enum Stop: Equatable, Sendable {
            case stay
            /// Under six hours before the next flight.
            case layover
            /// Under `YearReviewRules.minimumCityStay`.
            case stopover
            var isShort: Bool { self != .stay }
        }

        var kind: Kind
        var from: Int
        var to: Int
        /// Radians of the great circle.
        var angle: Double
        var meters: Double
        /// Days since January 1, on the clock of the place.
        var departureDay: Double
        var arrivalDay: Double
        var stop: Stop
        /// A short stop the person does not count as a visit: a small label, or none, and
        /// nothing added to the countries.
        var isPassedThrough: Bool
        /// How many times this pair has been flown, this one included.
        var repetition: Int
        /// Top of the arc, in globe radii.
        var height: Double
        var start = 0.0
        var end = 0.0
        /// Seconds the picture rests after landing.
        var hold = 0.0
        /// Before and after this leg.
        var metersBefore = 0.0
        var flightsBefore = 0

        var metersAfter: Double { metersBefore + meters }
        var flightsAfter: Int { flightsBefore + (kind == .flight ? 1 : 0) }
    }

    struct Milestone: Equatable, Sendable {
        var time: Double
        /// Times around the Earth.
        var laps: Int
    }

    /// A country the person landed in, from the moment its outline lights up.
    struct Landing: Equatable, Sendable {
        var countryCode: String
        var time: Double
        var isHome: Bool
        /// Where in the year, for the outline's color.
        var day: Double
    }

    /// A name in the growing list of places, from the first landing there.
    struct Listing: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case country, city }

        var kind: Kind
        var name: String
        var countryCode: String?
        var time: Double
    }

    /// The numbers at one moment.
    struct Readout: Equatable, Sendable {
        var meters: Double
        var flights: Int
        var airports: Int
        var countries: Int
        /// The playhead of the year bar, and the date above the distance.
        var day: Double
        var dateDay: Double
        /// 0 while flying, 1 once the finale is up.
        var finale: Double
        var milestone: (laps: Int, opacity: Double)?

        static func == (a: Readout, b: Readout) -> Bool {
            a.meters == b.meters && a.flights == b.flights && a.airports == b.airports && a.countries == b.countries
                && a.day == b.day && a.dateDay == b.dateDay && a.finale == b.finale && a.milestone?.laps == b.milestone?.laps
        }
    }

    static let earthMeters = 40_075_017.0
    /// Two airports this close are one place to the camera (SFO and OAK).
    static let sameAreaMeters = 60_000.0
    /// A gap longer than this is a flight Moves does not know about, not a drive.
    static let longestGroundGapMeters = 1_500_000.0
    static let layoverSeconds: TimeInterval = 6 * 3600

    let year: Int
    let options: FlightFilmOptions
    let layout: FlightFilmLayout
    let places: [Place]
    let legs: [Leg]
    let landings: [Landing]
    /// In the order they are reached, home first; empty unless the list is asked for. Its
    /// countries are exactly the ones `landings` counts.
    let listings: [Listing]
    let milestones: [Milestone]
    /// What the large type says when, one after another (`Layout.routes` only).
    let headlines: [Headline]
    /// Place index → the moment it first shows.
    let placeTimes: [Int: Double]
    /// The opening ends, the last leg ends, and the video ends.
    let opening: Double
    let finaleStart: Double
    let duration: Double
    let daysInYear: Double

    private let track: [CameraSample]
    private static let samplesPerSecond = 60.0

    struct CameraSample: Sendable {
        var target: FlightFilmVector
        var logDistance: Double
        var tilt: Double
        var lift: Double
    }

    // MARK: Building

    /// Nil when nothing is left to fly. `countedCountries` are the countries the year in
    /// review counts; a landing anywhere else shows but adds nothing to the count, unless it
    /// is a short stop and `ShortStops.visit` is chosen.
    init?(
        flights: [YearReviewStats.Flight],
        year: Int,
        countedCountries: Set<String> = [],
        options: FlightFilmOptions = FlightFilmOptions(),
        timeZone: (YearReviewStats.Endpoint) -> TimeZone = { FlightFilmPlan.nauticalZone($0) }
    ) {
        typealias M = FlightFilmMath
        let flown = Self.flightsShown(flights, year: year, options: options, timeZone: timeZone)
        guard !flown.isEmpty else { return nil }

        self.year = year
        self.options = options
        let layout = FlightFilmLayout.make(options.shape)
        self.layout = layout
        let daysInYear = Self.isLeap(year) ? 366.0 : 365.0
        self.daysInYear = daysInYear

        // Places and legs.
        var places: [Place] = []
        var indexByKey: [String: Int] = [:]
        func placeIndex(_ end: YearReviewStats.Endpoint) -> Int {
            let key = Self.key(end)
            if let index = indexByKey[key] { return index }
            let country = end.countryCode?.uppercased()
            places.append(Place(key: key, name: end.name, code: end.code, countryCode: country?.isEmpty == false ? country : nil,
                                point: M.point(latitude: end.latitude, longitude: end.longitude)))
            indexByKey[key] = places.count - 1
            return places.count - 1
        }

        var legs: [Leg] = []
        var pairCounts: [String: Int] = [:]
        for (index, flight) in flown.enumerated() {
            let from = placeIndex(flight.from)
            let to = placeIndex(flight.to)
            let departureDay = Self.day(of: flight.departure, year: year, zone: timeZone(flight.from), days: daysInYear)
            if let last = legs.last, last.to != from {
                let gap = M.angle(places[last.to].point, places[from].point)
                let gapMeters = gap * Self.earthMeters / (2 * .pi)
                if gapMeters > Self.sameAreaMeters {
                    let drawn = options.showsGroundGaps && gapMeters <= Self.longestGroundGapMeters
                    legs.append(Leg(kind: drawn ? .ground : .hidden, from: last.to, to: from, angle: gap, meters: 0,
                                    departureDay: departureDay, arrivalDay: departureDay,
                                    stop: drawn ? .stay : .layover, isPassedThrough: !drawn, repetition: 1, height: 0))
                }
            }
            let arrival = flight.arrival ?? flight.departure.addingTimeInterval(flight.meters / 230 + 2_400)
            var stop = Leg.Stop.stay
            if index + 1 < flown.count {
                let next = flown[index + 1]
                let wait = next.departure.timeIntervalSince(arrival)
                // Back where the last flight began is a day trip, not a change of planes.
                let isReturn = Self.key(next.to) == Self.key(flight.from)
                if Self.key(next.from) == Self.key(flight.to), !isReturn, wait < YearReviewRules.minimumCityStay {
                    stop = wait < Self.layoverSeconds ? .layover : .stopover
                }
            }
            let angle = M.angle(places[from].point, places[to].point)
            let pair = [places[from].key, places[to].key].sorted().joined(separator: "|")
            let repetition = (pairCounts[pair] ?? 0) + 1
            pairCounts[pair] = repetition
            // Flown again, the arc goes a little higher, so five crossings read as five lines.
            let lifted = 1 + 0.42 * Double(min(repetition, 9) - 1)
            legs.append(Leg(
                kind: .flight, from: from, to: to, angle: angle, meters: max(flight.meters, 0),
                departureDay: departureDay,
                arrivalDay: max(departureDay, Self.day(of: arrival, year: year, zone: timeZone(flight.to), days: daysInYear)),
                stop: stop, isPassedThrough: stop.isShort && options.shortStops != .visit, repetition: repetition,
                height: min((0.012 + 0.12 * pow(angle / 2, 1.2)) * lifted, 0.4)))
        }

        // Time.
        let factor = options.pace.factor
        let isShort = (options.lengthLimit.seconds ?? 99) <= 15
        var opening = (options.showsTitle ? (isShort ? 1.7 : 2.6) : 1.3)
        var finale = options.showsFinale ? (isShort ? 3.2 : 5.6) : 1.2
        var seen: Set<Int> = [legs[0].from]
        var unscaled = 0.0
        let framing = options.layout == .routes ? FlightFilmFraming(places: places, layout: layout, options: options) : nil
        if let framing {
            framing.setTimes(of: &legs)
            unscaled = legs.reduce(0) { $0 + $1.end + $1.hold }
        }
        for index in legs.indices where framing == nil {
            let leg = legs[index]
            let base = 0.54 + pow(leg.angle / 2, 0.75)
            let isFirstVisit = seen.insert(leg.to).inserted
            legs[index].end = base * (leg.repetition > 1 ? 0.78 : 1) * factor
            var hold = leg.isPassedThrough ? 0.12 : (isFirstVisit ? 0.66 : 0.24)
            if index == legs.count - 1 { hold = 0.5 }
            legs[index].hold = hold * factor
            unscaled += legs[index].end + legs[index].hold
        }
        var scale = 1.0
        if let limit = options.lengthLimit.seconds, opening + finale + unscaled > limit {
            // Leave the flights at least half the video.
            let ends = opening + finale
            let allowed = max(limit - ends, limit * 0.5)
            let shrink = min((limit - allowed) / ends, 1)
            opening *= shrink
            finale *= shrink
            scale = (limit - opening - finale) / unscaled
        }
        var clock = opening
        var meters = 0.0
        var flightCount = 0
        for index in legs.indices {
            let length = legs[index].end * scale
            legs[index].start = clock
            legs[index].end = clock + length
            legs[index].hold *= scale
            clock = legs[index].end + legs[index].hold
            legs[index].metersBefore = meters
            legs[index].flightsBefore = flightCount
            meters = legs[index].metersAfter
            flightCount = legs[index].flightsAfter
        }
        self.places = places
        self.legs = legs
        self.opening = opening
        self.finaleStart = clock
        self.duration = clock + finale

        // What shows from when.
        var placeTimes: [Int: Double] = [legs[0].from: 0]
        for leg in legs where leg.kind != .hidden {
            if placeTimes[leg.to] == nil { placeTimes[leg.to] = leg.end }
        }
        for leg in legs where placeTimes[leg.from] == nil { placeTimes[leg.from] = leg.start }
        self.placeTimes = placeTimes

        func counts(_ code: String) -> Bool { countedCountries.isEmpty || countedCountries.contains(code) }
        var landings: [Landing] = []
        if let home = places[legs[0].from].countryCode {
            landings.append(Landing(countryCode: home, time: max(opening - 0.6, 0), isHome: true, day: legs[0].departureDay))
        }
        for leg in legs where leg.kind != .hidden && !leg.isPassedThrough {
            // A short stop made a visit counts without asking the year in review.
            guard let code = places[leg.to].countryCode, leg.stop.isShort || counts(code),
                  !landings.contains(where: { $0.countryCode == code }) else { continue }
            landings.append(Landing(countryCode: code, time: leg.end, isHome: false, day: leg.arrivalDay))
        }
        self.landings = landings
        self.listings = Self.listings(places: places, legs: legs, landings: landings, list: options.placeList)

        var milestones: [Milestone] = []
        var lap = 1
        while Double(lap) * Self.earthMeters <= meters, lap <= 50 {
            let mark = Double(lap) * Self.earthMeters
            if let leg = legs.first(where: { $0.metersAfter >= mark && $0.meters > 0 }) {
                let part = M.inverseStep((mark - leg.metersBefore) / leg.meters)
                milestones.append(Milestone(time: leg.start + part * (leg.end - leg.start), laps: lap))
            }
            lap += 1
        }
        self.milestones = milestones

        if let framing {
            self.headlines = Self.headlines(legs: legs, options: options, opening: opening, finaleStart: clock)
            self.track = framing.track(legs: legs, opening: opening, finaleStart: clock, duration: clock + finale,
                                       finale: Self.finaleView(places: places, legs: legs, layout: layout), samplesPerSecond: Self.samplesPerSecond)
        } else {
            self.headlines = []
            self.track = Self.cameraTrack(places: places, legs: legs, layout: layout, options: options,
                                          opening: opening, finaleStart: clock, duration: clock + finale)
        }
    }

    /// Home, then every country that counts and every city in one, at the first landing there.
    private static func listings(
        places: [Place], legs: [Leg], landings: [Landing], list: FlightFilmOptions.PlaceList
    ) -> [Listing] {
        guard list != .none else { return [] }
        var listings: [Listing] = []
        var countries: Set<String> = []
        var cities: Set<String> = []
        func arrive(_ place: Place, at time: Double) {
            let code = place.countryCode
            if let code {
                guard landings.contains(where: { $0.countryCode == code && ($0.time <= time || $0.isHome) }) else { return }
                if list.hasCountries, countries.insert(code).inserted {
                    listings.append(Listing(kind: .country, name: YearReviewFormat.countryTitle(code: code), countryCode: code, time: time))
                }
            }
            // Two airports of one city are one city.
            let city = "\(code ?? "")|\(place.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))"
            if list.hasCities, cities.insert(city).inserted {
                listings.append(Listing(kind: .city, name: place.name, countryCode: code, time: time))
            }
        }
        arrive(places[legs[0].from], at: 0)
        for leg in legs where leg.kind != .hidden && !leg.isPassedThrough { arrive(places[leg.to], at: leg.end) }
        return listings
    }

    /// The flights the options leave in, in order of departure.
    static func flightsShown(
        _ flights: [YearReviewStats.Flight],
        year: Int,
        options: FlightFilmOptions,
        timeZone: (YearReviewStats.Endpoint) -> TimeZone = { FlightFilmPlan.nauticalZone($0) }
    ) -> [YearReviewStats.Flight] {
        flights.filter { flight in
            guard !options.excludedFlightIDs.contains(flight.id), isUsable(flight.from), isUsable(flight.to),
                  key(flight.from) != key(flight.to) else { return false }
            guard options.firstMonth > 1 || options.lastMonth < 12 else { return true }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone(flight.from)
            let parts = calendar.dateComponents([.year, .month], from: flight.departure)
            // A ledger date just over New Year still belongs to this year's first or last month.
            let month = (parts.year ?? year) < year ? 1 : (parts.year ?? year) > year ? 12 : parts.month ?? 1
            return month >= options.firstMonth && month <= options.lastMonth
        }
        .sorted { $0.departure < $1.departure }
    }

    private static func isUsable(_ end: YearReviewStats.Endpoint) -> Bool {
        end.latitude.isFinite && end.longitude.isFinite && abs(end.latitude) <= 90 && abs(end.longitude) <= 180
            && !(end.latitude == 0 && end.longitude == 0)
    }

    static func key(_ end: YearReviewStats.Endpoint) -> String {
        if let code = end.code, !code.isEmpty { return code.uppercased() }
        return "\((end.latitude * 5).rounded()),\((end.longitude * 5).rounded())"
    }

    static func nauticalZone(_ end: YearReviewStats.Endpoint) -> TimeZone {
        TimeZone(secondsFromGMT: Int((end.longitude / 15).rounded()) * 3600) ?? TimeZone(secondsFromGMT: 0)!
    }

    private static func isLeap(_ year: Int) -> Bool { (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 }

    /// Noon of the local day, as days since January 1.
    private static func day(of date: Date, year: Int, zone: TimeZone, days: Double) -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let localYear = parts.year else { return 0.5 }
        if localYear < year { return 0.5 }
        if localYear > year { return days - 0.5 }
        var plain = Calendar(identifier: .gregorian)
        plain.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let midnight = plain.date(from: DateComponents(year: year, month: parts.month, day: parts.day)),
              let newYear = plain.date(from: DateComponents(year: year, month: 1, day: 1)) else { return 0.5 }
        return midnight.timeIntervalSince(newYear) / 86_400 + 0.5
    }

    // MARK: Camera

    private static func cameraTrack(
        places: [Place], legs: [Leg], layout: FlightFilmLayout, options: FlightFilmOptions,
        opening: Double, finaleStart: Double, duration: Double
    ) -> [CameraSample] {
        typealias M = FlightFilmMath
        let home = places[legs[0].from].point
        let last = places[legs[legs.count - 1].to].point
        let average = (finaleStart - opening) / Double(legs.count)
        // Many flights in little time: stand back, or the picture never settles.
        let standBack = M.clamp(0.85 / max(average, 0.05), 1, 2.1)
        var closeness = layout.distanceScale
        var tilt = 0.42
        switch options.camera {
        case .follow: break
        case .close:
            closeness *= 0.7
            tilt = 0.62
        case .wide:
            tilt = 0.12
        }
        func scaled(_ distance: Double) -> Double {
            let value = distance * closeness * standBack
            return options.camera == .wide ? max(value * 1.2, 2.5 * layout.distanceScale) : value
        }

        let homeDegrees = M.latitudeLongitude(home)
        let from = M.point(latitude: homeDegrees.latitude * 0.32, longitude: homeDegrees.longitude + 62)
        let finale = finaleView(places: places, legs: legs, layout: layout)

        func raw(_ time: Double) -> CameraSample {
            if time < opening {
                let eased = M.step(0, opening, time)
                let start = layout.distance(radius: layout.openingRadius)
                return CameraSample(target: M.slerp(from, home, M.step(0, 0.8, time / opening)),
                                    logDistance: M.mix(log(start), log(scaled(1)), eased),
                                    tilt: M.mix(0, tilt, eased), lift: M.mix(layout.liftOpening, layout.lift, eased))
            }
            if time > finaleStart - 0.2 {
                let passed = time - finaleStart + 0.2
                let total = duration - finaleStart
                let eased = M.step(0, min(2.2, total * 0.6), passed)
                // Turns on past the end, so the last picture is still moving.
                let turn = pow(M.step(0, total + 2.2, passed + 0.4) / M.step(0, total + 2.2, total + 0.6), 1.15)
                let distance = M.mix(scaled(0.95), finale.distance, eased)
                return CameraSample(target: M.slerp(last, finale.target, turn), logDistance: log(distance),
                                    tilt: M.mix(tilt, 0, eased), lift: M.mix(layout.lift, layout.liftFinale, eased))
            }
            let leg = legs[index(at: time, in: legs)]
            let part = M.step(leg.start, leg.end, time)
            let near = M.clamp(0.42 + leg.angle * 0.62, 0.5, 1)
            let away = time > leg.end ? 0 : sin(.pi * part) * M.clamp(leg.angle * 0.75 - 0.1, 0, 1.35)
            return CameraSample(target: M.slerp(places[leg.from].point, places[leg.to].point, part),
                                logDistance: log(scaled(near + away)), tilt: tilt, lift: layout.lift)
        }

        let count = Int((duration * samplesPerSecond).rounded(.up)) + 2
        let samples = (0..<count).map { raw(Double($0) / samplesPerSecond) }

        // Smoothed with a bell a fifth of a second wide, so nothing jerks.
        return smoothed(samples, spread: 0.2 * M.clamp(average / 1.2, 0.55, 1.3) * samplesPerSecond)
    }

    /// Each sample as the average of those around it, under a bell of this many samples.
    static func smoothed(_ samples: [CameraSample], spread: Double) -> [CameraSample] {
        typealias M = FlightFilmMath
        let count = samples.count
        let reach = Int((spread * 3).rounded(.up))
        let weights = (-reach...reach).map { exp(-0.5 * pow(Double($0) / spread, 2)) }
        let sum = weights.reduce(0, +)
        return samples.indices.map { center in
            var target = FlightFilmVector()
            var logDistance = 0.0
            var tilt = 0.0
            var lift = 0.0
            for (offset, weight) in weights.enumerated() {
                let sample = samples[min(max(center + offset - reach, 0), count - 1)]
                target += sample.target * weight
                logDistance += sample.logDistance * weight
                tilt += sample.tilt * weight
                lift += sample.lift * weight
            }
            return CameraSample(target: M.normalized(target), logDistance: logDistance / sum, tilt: tilt / sum, lift: lift / sum)
        }
    }

    /// The last picture: every route in view, the whole globe when they span it.
    static func finaleView(
        places: [Place], legs: [Leg], layout: FlightFilmLayout
    ) -> (target: FlightFilmVector, distance: Double) {
        typealias M = FlightFilmMath
        var sum = FlightFilmVector()
        var spots: [FlightFilmVector] = []
        for leg in legs where leg.kind != .hidden {
            for step in 0...4 {
                let spot = M.slerp(places[leg.from].point, places[leg.to].point, Double(step) / 4)
                sum += spot
                spots.append(spot)
            }
        }
        let middle = M.length(sum) > 0.05 * Double(spots.count) ? M.normalized(sum) : places[legs[0].from].point
        var degrees = M.latitudeLongitude(middle)
        // A little below the routes, so they arch over the globe, and never over a pole.
        degrees.latitude = M.clamp(degrees.latitude * 0.76, -38, 38)
        let target = M.point(latitude: degrees.latitude, longitude: degrees.longitude)
        let reach = spots.map { M.angle(target, $0) }.max() ?? 1
        return (target, min(layout.distance(radius: layout.finaleRadius), max(0.9 * layout.distanceScale, reach * 3.8)))
    }

    func camera(at time: Double) -> FlightFilmCamera {
        let place = min(max(time * Self.samplesPerSecond, 0), Double(track.count - 1))
        let index = min(Int(place), track.count - 2)
        let part = place - Double(index)
        let a = track[index]
        let b = track[index + 1]
        return FlightFilmCamera(
            target: a.target + (b.target - a.target) * part,
            distance: exp(FlightFilmMath.mix(a.logDistance, b.logDistance, part)),
            tilt: FlightFilmMath.mix(a.tilt, b.tilt, part),
            lift: FlightFilmMath.mix(a.lift, b.lift, part), layout: layout)
    }

    // MARK: Reading a moment

    private static func index(at time: Double, in legs: [Leg]) -> Int {
        var low = 0
        var high = legs.count - 1
        while low < high {
            let middle = (low + high) / 2
            if time < legs[middle].end + legs[middle].hold { high = middle } else { low = middle + 1 }
        }
        return low
    }

    /// The leg under way, or the one just landed.
    func legIndex(at time: Double) -> Int { Self.index(at: time, in: legs) }

    /// 0 at take-off, 1 at landing.
    func progress(of leg: Leg, at time: Double) -> Double { FlightFilmMath.step(leg.start, leg.end, time) }

    /// On the arc of `leg`, a hair above the ground at both ends.
    func point(on leg: Leg, _ part: Double) -> FlightFilmVector {
        FlightFilmMath.slerp(places[leg.from].point, places[leg.to].point, part)
            * (1.002 + leg.height * sin(.pi * FlightFilmMath.clamp(part)))
    }

    func readout(at time: Double) -> Readout {
        typealias M = FlightFilmMath
        let index = legIndex(at: time)
        let leg = legs[index]
        let part = time < leg.start ? 0 : progress(of: leg, at: time)
        let finale = options.showsFinale ? M.step(finaleStart, finaleStart + min(1.6, (duration - finaleStart) * 0.4), time) : 0
        let next = index + 1 < legs.count ? legs[index + 1] : nil

        var day: Double
        if time < opening {
            day = M.mix(0, leg.departureDay, M.step(opening - 0.5, opening, time))
        } else if time <= leg.end {
            day = M.mix(leg.departureDay, leg.arrivalDay, part)
        } else if let next {
            day = M.mix(leg.arrivalDay, next.departureDay, M.step(leg.end, leg.end + leg.hold, time))
        } else {
            day = leg.arrivalDay
        }
        let dateDay = time <= leg.end ? M.mix(leg.departureDay, leg.arrivalDay, part) : leg.arrivalDay

        var milestone: (laps: Int, opacity: Double)?
        if options.showsMilestones, finale == 0 {
            for mark in milestones where time >= mark.time && time < mark.time + 1.9 {
                let opacity = min(M.step(mark.time, mark.time + 0.2, time), 1 - M.step(mark.time + 1.6, mark.time + 1.9, time))
                milestone = (mark.laps, opacity)
            }
        }
        return Readout(
            meters: leg.metersBefore + leg.meters * part,
            flights: time >= leg.start ? leg.flightsAfter : leg.flightsBefore,
            airports: airportCount(at: time),
            countries: landings.filter { time >= $0.time || $0.isHome }.count,
            day: day, dateDay: dateDay, finale: finale, milestone: milestone)
    }

    private func airportCount(at time: Double) -> Int {
        placeTimes.values.reduce(0) { $0 + ($1 <= time ? 1 : 0) }
    }

    var totalMeters: Double { legs.last?.metersAfter ?? 0 }
}
