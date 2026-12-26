import CoreLocation
import Foundation

/// The numbers behind the rules of the year in review, in one place so they can be tuned.
enum YearReviewTuning {
    /// Between two stops in the same city, a gap up to this long counts as time in that
    /// city: trips around town, or a night the phone recorded no stop.
    static let longestFilledGap: TimeInterval = 30 * 3600

    /// Below this average speed an unidentified trip was on foot (2.5 m/s is 9 km/h).
    static let slowBandCeiling = 2.5
    /// Below this it was a bike, a motorbike, city traffic or a boat (12 m/s is 43 km/h);
    /// above it, open road or rail.
    static let midBandCeiling = 12.0

    /// A walk or an unidentified trip this long and this slow is the phone's position
    /// wandering while the person sat still (0.35 m/s is 1.3 km/h).
    static let driftMinimumDuration: TimeInterval = 2 * 3600
    static let driftMaximumSpeed = 0.35
    /// An unidentified trip this long is a hole in the record, whatever its speed. The
    /// importers already drop these (`ImportedHistoryGap`); this catches recorded ones.
    static let unidentifiedDriftMinimumDuration: TimeInterval = 6 * 3600

    static let maximumTripGroupQuestions = 3
    static let cityNameCount = 4
    /// The names never change a number, but they are on every frame.
    static let cityNamesImpact = 0.05
    /// Photos offered for a city, spread over the time spent there; the story scores them
    /// on the phone and the best one goes on the polaroid.
    static let photosPerCity = 36
    /// With less identified time moving than this, hours of the day say nothing.
    static let minimumRhythmSeconds: TimeInterval = 10 * 3600
    /// Photos copied from one stay.
    static let photosPerStay = 12

    /// A confirmed flight the timeline did not record lasts its distance at this speed
    /// plus the time on the ground at both ends.
    static let cruiseSpeed = 230.0
    static let groundTimePerFlight: TimeInterval = 30 * 60
    /// How far from an airport a recorded flight may begin or end and still be that flight.
    static let ledgerEndpointReach = 150_000.0
    /// How far from an airport a recorded flight may begin or end and take its name.
    static let airportNamingReach = 80_000.0
    /// A confirmation gives the local date only: the recorded flight may start this long
    /// before or after midnight UTC of that date. The local day begins up to 14 hours
    /// before it (UTC+14) and ends up to 36 hours after it (UTC-12), plus four hours for a
    /// trip that begins on the way to the airport, or a late departure.
    static let ledgerWindowBefore: TimeInterval = 18 * 3600
    static let ledgerWindowAfter: TimeInterval = 40 * 3600
}

/// How fast an unidentified trip went, which is most of what can be said about it.
enum YearReviewSpeedBand: String, CaseIterable, Sendable {
    case slow
    case mid
    case fast

    init(speed: Double) {
        if speed < YearReviewTuning.slowBandCeiling {
            self = .slow
        } else if speed < YearReviewTuning.midBandCeiling {
            self = .mid
        } else {
            self = .fast
        }
    }
}

/// Text from `YearReviewCopy`, with plain English standing in until the key exists.
enum YearReviewDataCopy {
    static func text(_ key: String, fallback: String) -> String {
        YearReviewCopy.has(key) ? YearReviewCopy.text(key) : fallback
    }

    /// Ground ways of travel the app knows by itself, in the order Insights lists them.
    static let builtInGroundModes: [TransportMode] = [
        .walking, .running, .cycling, .swimming, .automotive, .train, .boat
    ]

    static func builtInGroundMode(_ id: String) -> TransportMode? {
        guard let mode = TransportMode(rawValue: id), builtInGroundModes.contains(mode) else { return nil }
        return mode
    }

    static func modeLabel(_ mode: TransportMode) -> String {
        text("mode.\(mode.rawValue)", fallback: mode.title)
    }

    static func optionLabel(id: String) -> String {
        var fallback = id.prefix(1).uppercased() + String(id.dropFirst())
        if let mode = TransportMode(rawValue: id) { fallback = mode.title }
        return text("option.\(id)", fallback: fallback)
    }

    static var unknownPlace: String {
        text("flight.unknownPlace", fallback: "Unknown")
    }

    static var elsewhere: String {
        text("question.tripGroup.elsewhere", fallback: "Elsewhere")
    }

    static var notInLedgerNote: String {
        text("flights.note.notInLedger", fallback: "Not in your confirmations")
    }

    static var inferredFlightNote: String {
        text("flights.note.inferred", fallback: "Worked out from where you were before and after")
    }

    static var possibleFlightNote: String {
        text("flights.note.possible", fallback: "This may have been a drive or a train")
    }
}

/// The year's trips read once, with what the answers make of each.
///
/// Stats and questions both start here, so a trip is drift, or in a group, or counted
/// under a mode, in exactly one way for both.
struct YearReviewAnalysis {
    /// What becomes of a ground part once the answers are applied.
    enum Fate: Equatable {
        /// Drift the person left out, or a group answered "not real trips".
        case leftOut
        /// Still no way of travel.
        case unidentified
        /// Counted under this mode id. `option` is set when an answer put it there.
        case mode(id: String, option: YearReviewQuestion.ModeOption?)
    }

    struct GroundPart {
        var part: YearReviewSource.Part
        var isDrift: Bool
        /// The trip group this part would be asked about; nil for identified or confirmed
        /// parts and for drift.
        var groupID: String?
        var countryCode: String?
        var band: YearReviewSpeedBand
        var fate: Fate
        /// The person chose or confirmed the mode this part is counted under.
        var isConfirmed: Bool
    }

    let year: Int
    let calendar: Calendar
    let now: Date
    /// Every part filed on a day of the year, flights included, oldest first.
    let yearParts: [YearReviewSource.Part]
    /// The year before over the same dates: all of it once the year is over, up to
    /// today's date a year ago while it is in progress (as Insights compares).
    let previousParts: [YearReviewSource.Part]
    /// The year's flights the timeline recorded, and the ones it has no flight for
    /// (`YearReviewFlightGaps`).
    let planeParts: [YearReviewSource.Part]
    let inferredFlights: [YearReviewInferredFlight]
    /// Flights of the year before over the same dates, both kinds.
    let previousFlightMeters: Double
    let ground: [GroundPart]
    /// Ground distance of the year before over the same dates, before any answer.
    let previousRawGroundMeters: Double

    init(source: YearReviewSource, answers: YearReviewAnswers, now: Date, airports: AirportIndex?) {
        let calendar = source.calendar
        let year = source.year
        self.year = year
        self.calendar = calendar
        self.now = now

        let ordered = source.parts.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.id < $1.id
        }
        let yearParts = ordered.filter { calendar.component(.year, from: $0.dayStart) == year }
        self.yearParts = yearParts

        let inProgress = calendar.component(.year, from: now) == year
        var cutoff: Date?
        if inProgress,
           let yearAgo = calendar.date(byAdding: .year, value: -1, to: calendar.startOfDay(for: now)) {
            cutoff = calendar.date(byAdding: .day, value: 1, to: yearAgo)
        }
        func isInYearBefore(_ part: YearReviewSource.Part) -> Bool {
            guard calendar.component(.year, from: part.dayStart) == year - 1 else { return false }
            if let cutoff { return part.dayStart < cutoff }
            return true
        }
        let previousParts = ordered.filter(isInYearBefore)
        self.previousParts = previousParts

        let missing = YearReviewFlightGaps.flights(in: source, airports: airports)
        inferredFlights = missing.filter { calendar.component(.year, from: $0.part.dayStart) == year }
        // A trip that was really a flight is not ground travel, unless the person says the
        // flight did not happen.
        let flown = Set(missing.filter { flight in
            answers.flights[YearReviewFlights.candidateID(for: flight.part)] ?? flight.isCertain
        }.flatMap(\.replacedPartIDs))

        planeParts = yearParts.filter(\.isFlight)
        ground = yearParts.filter { !$0.isFlight && !flown.contains($0.id) }.map { part in
            Self.groundPart(part, year: year, answers: answers)
        }
        previousFlightMeters = previousParts.reduce(0) { $0 + ($1.isFlight ? max($1.meters, 0) : 0) }
            + missing.reduce(0) { $0 + ($1.isCertain && isInYearBefore($1.part) ? $1.part.meters : 0) }
        previousRawGroundMeters = previousParts.reduce(0) {
            $0 + ($1.isFlight || flown.contains($1.id) ? 0 : max($1.meters, 0))
        }
    }

    private static func groundPart(
        _ part: YearReviewSource.Part,
        year: Int,
        answers: YearReviewAnswers
    ) -> GroundPart {
        let confirmed = part.isConfirmed
        let unknown = part.isUnknownMode
        let isDrift = Self.isDrift(part)
        let band = YearReviewSpeedBand(speed: part.speed)
        let country = countryCode(part.startCountryCode) ?? countryCode(part.endCountryCode)
        let groupID: String? = (unknown && !confirmed && !isDrift)
            ? Self.groupID(year: year, countryCode: country, band: band)
            : nil

        var fate: Fate = unknown ? .unidentified : .mode(id: part.mode.rawValue, option: nil)
        var isConfirmed = confirmed && !unknown
        if isDrift, answers.leavesOutDrift == true {
            fate = .leftOut
        } else if let groupID, let answer = answers.tripGroups[groupID] {
            switch answer {
            case .mode(let option):
                if let mode = TransportMode(rawValue: option.id),
                   YearReviewDataCopy.builtInGroundMode(option.id) == nil {
                    // "unknown", "stationary" and "plane" are not ground answers.
                    fate = mode == .plane ? .leftOut : .unidentified
                } else {
                    fate = .mode(id: option.id, option: option)
                    isConfirmed = true
                }
            case .notTrips:
                fate = .leftOut
            case .unsure:
                fate = .unidentified
            }
        }
        return GroundPart(
            part: part,
            isDrift: isDrift,
            groupID: groupID,
            countryCode: country,
            band: band,
            fate: fate,
            isConfirmed: isConfirmed
        )
    }

    /// Long and barely moving, and nobody vouched for it.
    static func isDrift(_ part: YearReviewSource.Part) -> Bool {
        guard !part.isFlight, !part.isConfirmed else { return false }
        let unknown = part.isUnknownMode
        if unknown || part.mode == .walking,
           part.duration >= YearReviewTuning.driftMinimumDuration,
           part.speed < YearReviewTuning.driftMaximumSpeed {
            return true
        }
        return unknown && part.duration >= YearReviewTuning.unidentifiedDriftMinimumDuration
    }

    /// Stable from run to run: the same trips land in the same group and keep its answer.
    static func groupID(year: Int, countryCode: String?, band: YearReviewSpeedBand) -> String {
        "group-\(year)-\(countryCode ?? "elsewhere")-\(band.rawValue)"
    }

    static func countryCode(_ value: String?) -> String? {
        guard let code = value?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              code.count == 2 else { return nil }
        return code
    }

    /// Ground distance and time before any answer: what the questions' shares are of.
    var rawGroundMeters: Double {
        ground.reduce(0) { $0 + max($1.part.meters, 0) }
    }

    var rawGroundSeconds: TimeInterval {
        ground.reduce(0) { $0 + max($1.part.duration, 0) }
    }

    /// Whether the year before has any trip at all in the span compared.
    var hasPreviousTrips: Bool {
        previousParts.contains { $0.meters > 0 || $0.duration > 0 }
    }
}

// MARK: - Places

/// The year's countries and cities, with the 16 hour rule and the person's names applied.
struct YearReviewPlaces {
    var cities: [YearReviewStats.City] = []
    var countries: [YearReviewStats.Country] = []
    /// Time in every country with any stay in the year, counted or not.
    var passedThroughSeconds: [String: TimeInterval] = [:]

    private struct CityDraft {
        var name: String
        var countryCode: String
        var seconds: TimeInterval = 0
        var latitudeSum = 0.0
        var longitudeSum = 0.0
        var coordinateCount = 0
        var photos: [YearReviewSource.Photo] = []
    }

    static func build(source: YearReviewSource, answers: YearReviewAnswers, now: Date) -> YearReviewPlaces {
        let calendar = source.calendar
        let year = source.year
        guard let yearStart = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let yearEnd = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else {
            return YearReviewPlaces()
        }
        let upper = min(yearEnd, now)
        let ordered = source.stays.sorted {
            if $0.arrival != $1.arrival { return $0.arrival < $1.arrival }
            return $0.id.uuidString < $1.id.uuidString
        }

        var drafts: [String: CityDraft] = [:]
        var countrySeconds: [String: TimeInterval] = [:]
        let resolved = ordered.map { VisitGeography.resolve($0.visitRecord) }
        for (index, stay) in ordered.enumerated() {
            // A stay still open runs to the next stay, or to now when it is the last one.
            let openEnd = index + 1 < ordered.count ? ordered[index + 1].arrival : now
            var end = max(stay.departure ?? openEnd, stay.arrival)
            // Time in a city is more than its stops: the trips around town and the gaps
            // the phone missed between two stops in the same city count as being there.
            // A gap longer than a missed night is not filled; nobody knows where that was.
            if index + 1 < ordered.count, let cityID = resolved[index].cityID,
               resolved[index + 1].cityID == cityID {
                let gap = ordered[index + 1].arrival.timeIntervalSince(end)
                if gap > 0, gap <= YearReviewTuning.longestFilledGap {
                    end = ordered[index + 1].arrival
                }
            }
            let from = max(stay.arrival, yearStart)
            let to = min(end, upper)
            let seconds = max(to.timeIntervalSince(from), 0)
            let beginsInYear = stay.arrival >= yearStart && stay.arrival < upper
            guard seconds > 0 || beginsInYear else { continue }

            let place = resolved[index]
            guard let country = place.countryCode else { continue }
            countrySeconds[country, default: 0] += seconds

            guard let cityID = place.cityID, let cityName = place.cityName else { continue }
            var draft = drafts[cityID] ?? CityDraft(name: cityName, countryCode: country)
            draft.seconds += seconds
            if let latitude = stay.latitude, let longitude = stay.longitude {
                draft.latitudeSum += latitude
                draft.longitudeSum += longitude
                draft.coordinateCount += 1
            }
            draft.photos.append(contentsOf: offeredPhotos(
                of: stay,
                zones: source.privacyZones,
                from: yearStart,
                to: yearEnd
            ))
            drafts[cityID] = draft
        }

        // Days are counted the way Insights counts them, from the same records.
        var visitsByDay: [Date: [InsightsVisitRecord]] = [:]
        for stay in source.stays {
            visitsByDay[stay.dayStart, default: []].append(stay.visitRecord)
        }
        let dayRecords = visitsByDay.keys.sorted().map { day in
            InsightsDayRecord(dayStart: day, visits: visitsByDay[day] ?? [])
        }
        let geography = InsightsGeographyBuilder.build(days: dayRecords, period: .year(year), calendar: calendar)

        let minimumStay = YearReviewRules.minimumCityStay
        var cities: [YearReviewStats.City] = []
        for (id, draft) in drafts {
            let known = geography.city(id)
            let hours = draft.seconds / 3600
            var latitude = 0.0
            var longitude = 0.0
            if let center = known?.center {
                latitude = center.latitude
                longitude = center.longitude
            } else if draft.coordinateCount > 0 {
                latitude = draft.latitudeSum / Double(draft.coordinateCount)
                longitude = draft.longitudeSum / Double(draft.coordinateCount)
            }
            let ownName = answers.cityNames[id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            cities.append(YearReviewStats.City(
                id: id,
                name: ownName.isEmpty ? draft.name : ownName,
                countryCode: draft.countryCode,
                hours: hours,
                days: known?.dayCount ?? max(Int((hours / 24).rounded(.up)), 1),
                latitude: latitude,
                longitude: longitude,
                qualifies: draft.seconds >= minimumStay && !answers.hiddenCityIDs.contains(id),
                photoAssetIDs: pick(draft.photos, limit: YearReviewTuning.photosPerCity)
            ))
        }
        cities.sort {
            if $0.hours != $1.hours { return $0.hours > $1.hours }
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.id < $1.id
        }

        var qualifyingCount: [String: Int] = [:]
        for city in cities where city.qualifies {
            qualifyingCount[city.countryCode, default: 0] += 1
        }
        let daysSoFar = Self.daysSoFar(yearStart: yearStart, yearEnd: yearEnd, now: now, calendar: calendar)
        var countries: [YearReviewStats.Country] = []
        for (code, seconds) in countrySeconds {
            let cityCount = qualifyingCount[code] ?? 0
            // An airport transit puts a stay in a country without making it visited.
            guard cityCount > 0 || seconds >= minimumStay else { continue }
            let hours = seconds / 3600
            let days = geography.country(code)?.dayCount ?? max(Int((hours / 24).rounded(.up)), 1)
            countries.append(YearReviewStats.Country(
                id: code,
                name: PlacesGeography.countryName(forCountryCode: code),
                days: days,
                hours: hours,
                cityCount: cityCount,
                shareOfYear: min(Double(days) / Double(daysSoFar), 1),
                region: YearReviewRegions.region(forCountryCode: code)
            ))
        }
        countries.sort {
            if $0.days != $1.days { return $0.days > $1.days }
            if $0.hours != $1.hours { return $0.hours > $1.hours }
            return $0.id < $1.id
        }
        return YearReviewPlaces(cities: cities, countries: countries, passedThroughSeconds: countrySeconds)
    }

    /// Days of the year up to and including today; the whole year once it is over.
    static func daysSoFar(yearStart: Date, yearEnd: Date, now: Date, calendar: Calendar) -> Int {
        let through = min(now, yearEnd)
        guard through > yearStart else { return 1 }
        let whole = calendar.dateComponents([.day], from: yearStart, to: through).day ?? 0
        return max(through < yearEnd ? whole + 1 : whole, 1)
    }

    /// The stay's photos that may be shown: none from Home or Work, none from inside a
    /// privacy circle, and only ones taken in the year.
    private static func offeredPhotos(
        of stay: YearReviewSource.Stay,
        zones: [PrivacyZone],
        from yearStart: Date,
        to yearEnd: Date
    ) -> [YearReviewSource.Photo] {
        guard !stay.isHomeOrWork, !stay.photos.isEmpty else { return [] }
        var stayCoordinate: CLLocationCoordinate2D?
        if let latitude = stay.latitude, let longitude = stay.longitude {
            stayCoordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
        if let stayCoordinate, zones.contains(where: { $0.contains(stayCoordinate) }) { return [] }
        return stay.photos.filter { photo in
            guard photo.capturedAt >= yearStart, photo.capturedAt < yearEnd, !photo.assetID.isEmpty else {
                return false
            }
            guard let latitude = photo.latitude, let longitude = photo.longitude else { return true }
            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            return !zones.contains { $0.contains(coordinate) }
        }
    }

    /// Up to `limit` photos spread over the time spent there, so six pictures of a city
    /// are not six of one afternoon. The timeline has no measure of a photo's quality;
    /// "best first" here is the middle of the stay outward.
    private static func pick(_ photos: [YearReviewSource.Photo], limit: Int) -> [String] {
        var seen: Set<String> = []
        let unique = photos
            .sorted {
                if $0.capturedAt != $1.capturedAt { return $0.capturedAt < $1.capturedAt }
                return $0.assetID < $1.assetID
            }
            .filter { seen.insert($0.assetID).inserted }
        guard unique.count > limit, limit > 0 else {
            return middleOutward(unique.map(\.assetID))
        }
        let step = Double(unique.count) / Double(limit)
        var chosen: [String] = []
        for slot in 0..<limit {
            let index = min(Int((Double(slot) + 0.5) * step), unique.count - 1)
            chosen.append(unique[index].assetID)
        }
        return middleOutward(chosen)
    }

    private static func middleOutward(_ ids: [String]) -> [String] {
        guard ids.count > 2 else { return ids }
        var result: [String] = []
        var low = (ids.count - 1) / 2
        var high = low + 1
        while low >= 0 || high < ids.count {
            if low >= 0 {
                result.append(ids[low])
                low -= 1
            }
            if high < ids.count {
                result.append(ids[high])
                high += 1
            }
        }
        return result
    }
}
