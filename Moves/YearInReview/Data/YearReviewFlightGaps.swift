import CoreLocation
import CryptoKit
import Foundation

/// Flights the timeline has no flight for, worked out from where the person was before and
/// after.
///
/// A trip built from photos is stored as a flight only when its average speed over the
/// whole silence between two photos is a flight's. A day without photos at either end of a
/// long flight brings that average down to a car's, and then nothing is stored at all. The
/// two stops are still there, a continent apart, so the flight can be read from them.
///
/// Every long jump between two stretches of stays is weighed once. It is a flight when:
/// - nothing on the ground is that fast over the whole gap, or
/// - it is so long that nobody drives it in the time there was, or
/// - the person was seen at an airport right before or right after it, or
/// - they had flown the other way: someone who arrived by plane has no car to drive home.
///
/// A jump that could as well have been a drive or a train is offered switched off. What the
/// timeline recorded always comes first: a recorded flight is never doubled, a recorded
/// drive is a drive, and a way of travel the person chose is never questioned.
struct YearReviewInferredFlight: Equatable {
    /// Written as a trip by plane, so it is counted, matched with a confirmation, and asked
    /// about exactly like a recorded flight.
    var part: YearReviewSource.Part
    /// False: it may have been a drive or a train, so it counts only once the person says so.
    var isCertain: Bool
    /// Recorded trips that are this same journey under the wrong way of travel. They leave
    /// the ground totals while the flight counts.
    var replacedPartIDs: Set<String>
}

enum YearReviewFlightGaps {
    /// Shorter than this, the airport wait makes a flight and a drive look alike.
    static let minimumMeters = 300_000.0
    /// Stays closer together than this are one stretch in one area.
    static let sameAreaMeters = 150_000.0
    /// How close two ends of an out and back trip must be to be the same place.
    static let samePlaceMeters = 100_000.0

    /// Faster than the fastest trains from door to door (250 km/h).
    static let flightOnlySpeed = 250 / 3.6
    /// Faster than any airliner (1,000 km/h): a clock or a place is wrong at one of the ends.
    static let impossibleSpeed = 1_000 / 3.6
    /// A stretch this short cannot vouch for itself when its timing is impossible.
    static let briefStretch: TimeInterval = 3 * 3600

    /// Over this distance, at this average or more, with nothing recorded on the way, a
    /// drive or a train is out of the question.
    static let longHaulMeters = 1_500_000.0
    static let longHaulSpeed = 60 / 3.6
    /// After a longer silence there is no telling when, or how often, the person flew.
    static let longestLongHaulGap: TimeInterval = 72 * 3600

    /// Inside the terminals. Hotels and city streets begin just beyond.
    static let atAirportMeters = 2_000.0
    /// On the airfield, for its name and for the time of departure: seen from the plane too.
    static let nearAirportMeters = 3_000.0
    static let airportWait: TimeInterval = 3 * 3600
    static let longestAirportGap: TimeInterval = 30 * 3600
    static let longestReturnGap: TimeInterval = 36 * 3600
    static let longestTimeAway: TimeInterval = 60 * 86_400

    /// A jump offered as a possible flight.
    static let minimumDoubtfulMeters = 500_000.0
    static let longestDoubtfulGap: TimeInterval = 30 * 3600
    static let longestDoubtfulLongHaulGap: TimeInterval = 14 * 86_400

    // MARK: Finding them

    /// The flights missing from both years of the source, oldest first.
    static func flights(in source: YearReviewSource, airports: AirportIndex?) -> [YearReviewInferredFlight] {
        guard source.infersFlights else { return [] }
        let stretches = stretches(of: source.stays)
        var jumps = zip(stretches, stretches.dropFirst()).compactMap {
            jump(from: $0, to: $1, parts: source.parts, airports: airports)
        }

        // Out by plane, back by plane, in either order.
        let recorded = source.parts.filter(\.isFlight).compactMap(Leg.init)
        let known = recorded + jumps.filter(\.isCertain).map(\.leg)
        for index in jumps.indices where !jumps[index].isCertain && jumps[index].gap <= longestReturnGap {
            jumps[index].isCertain = known.contains { jumps[index].leg.isOtherWay($0) }
        }

        let legs = recorded + jumps.map(\.leg)
        return jumps.compactMap { flight(for: $0, legs: legs, calendar: source.calendar, airports: airports) }
    }

    // MARK: Stretches of stays

    /// Consecutive stays in one area.
    private struct Stretch {
        var stays: [YearReviewSource.Stay]
        var start: Date
        var end: Date
        var first: CLLocationCoordinate2D
        var last: CLLocationCoordinate2D

        var length: TimeInterval { end.timeIntervalSince(start) }

        init(_ stay: YearReviewSource.Stay, at coordinate: CLLocationCoordinate2D) {
            stays = [stay]
            start = stay.arrival
            end = max(stay.departure ?? stay.arrival, stay.arrival)
            first = coordinate
            last = coordinate
        }

        mutating func add(_ other: Stretch) {
            stays += other.stays
            end = max(end, other.end)
            last = other.last
        }
    }

    private static func stretches(of stays: [YearReviewSource.Stay]) -> [Stretch] {
        var result: [Stretch] = []
        func append(_ stretch: Stretch) {
            if let last = result.last, distance(last.last, stretch.first) <= sameAreaMeters {
                result[result.count - 1].add(stretch)
            } else {
                result.append(stretch)
            }
        }
        for stay in stays.sorted(by: { ($0.arrival, $0.id.uuidString) < ($1.arrival, $1.id.uuidString) }) {
            guard let coordinate = stay.coordinate else { continue }
            append(Stretch(stay, at: coordinate))
        }

        // A single photo with a wrong place or clock puts the person across the world for a
        // minute. Such a stretch is taken out, the shortest first, until the rest is possible.
        while let wrong = result.indices.filter({ isImpossible($0, in: result) })
            .min(by: { result[$0].length < result[$1].length }) {
            let rest = result
            result = []
            for index in rest.indices where index != wrong { append(rest[index]) }
        }
        return result
    }

    private static func isImpossible(_ index: Int, in stretches: [Stretch]) -> Bool {
        let stretch = stretches[index]
        guard stretch.length < briefStretch else { return false }
        let before = index > 0 ? stretches[index - 1] : nil
        let after = index + 1 < stretches.count ? stretches[index + 1] : nil
        func isTooFast(_ a: Stretch, _ b: Stretch) -> Bool {
            distance(a.last, b.first) > impossibleSpeed * max(b.start.timeIntervalSince(a.end), 1)
        }
        if let before, isTooFast(before, stretch) { return true }
        if let after, isTooFast(stretch, after) { return true }
        // There and back again in less time than two flights take, airports included.
        if let before, let after, distance(before.last, after.first) <= sameAreaMeters {
            let both = distance(before.last, stretch.first) + distance(stretch.last, after.first)
            let needed = both / YearReviewTuning.cruiseSpeed + 4 * 3600
            return after.start.timeIntervalSince(before.end) < needed
        }
        return false
    }

    // MARK: Weighing a jump

    private struct Leg {
        var start: Date
        var end: Date
        var from: CLLocationCoordinate2D
        var to: CLLocationCoordinate2D

        init(start: Date, end: Date, from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) {
            self.start = start
            self.end = end
            self.from = from
            self.to = to
        }

        init?(_ part: YearReviewSource.Part) {
            guard let from = part.startCoordinate, let to = part.endCoordinate else { return nil }
            self.init(start: part.start, end: part.end, from: from, to: to)
        }

        func isOtherWay(_ other: Leg) -> Bool {
            let away = start >= other.end ? start.timeIntervalSince(other.end) : other.start.timeIntervalSince(end)
            return away >= 0 && away <= longestTimeAway
                && distance(from, other.to) <= samePlaceMeters && distance(to, other.from) <= samePlaceMeters
        }
    }

    private struct Jump {
        var leg: Leg
        var before: YearReviewSource.Stay
        var after: YearReviewSource.Stay
        var meters: Double
        var departureAirport: AirportIndex.Airport?
        var arrivalAirport: AirportIndex.Airport?
        var isCertain: Bool
        /// Worth offering when nothing makes it certain.
        var isPossible: Bool
        var replacedPartIDs: Set<String>

        var gap: TimeInterval { leg.end.timeIntervalSince(leg.start) }
    }

    private static func jump(
        from before: Stretch,
        to after: Stretch,
        parts: [YearReviewSource.Part],
        airports: AirportIndex?
    ) -> Jump? {
        guard let lastStay = before.stays.last, let firstStay = after.stays.first else { return nil }
        let meters = distance(before.last, after.first)
        guard meters >= minimumMeters else { return nil }
        let leg = Leg(start: before.end, end: after.start, from: before.last, to: after.first)
        let gap = max(leg.end.timeIntervalSince(leg.start), 0)
        let speed = meters / max(gap, 1)

        guard !isRecordedFlight(leg, meters: meters, parts: parts) else { return nil }

        // What was recorded in between, if it is this journey and not the ride to the airport.
        var replaced: Set<String> = []
        for part in parts where !part.isFlight && part.meters >= meters / 2 && covers(leg, part) {
            guard !part.isConfirmed, max(speed, part.speed) >= flightOnlySpeed else { return nil }
            replaced.insert(part.id)
        }

        let departure = airportSeen(in: before.stays, from: before.end.addingTimeInterval(-airportWait), to: before.end, airports: airports)
        let arrival = airportSeen(in: after.stays, from: after.start, to: after.start.addingTimeInterval(airportWait), airports: airports)
        let seenAtAirport = [departure, arrival].contains { ($0?.meters ?? .infinity) <= atAirportMeters }

        let isCertain = speed >= flightOnlySpeed
            || (meters >= longHaulMeters && speed >= longHaulSpeed && gap <= longestLongHaulGap)
            || (seenAtAirport && gap <= longestAirportGap)
        func isNearAirport(_ coordinate: CLLocationCoordinate2D) -> Bool {
            airports?.nearest(to: coordinate, within: YearReviewTuning.airportNamingReach) != nil
        }
        let isPossible = meters >= minimumDoubtfulMeters
            && gap <= (meters >= longHaulMeters ? longestDoubtfulLongHaulGap : longestDoubtfulGap)
            && isNearAirport(leg.from) && isNearAirport(leg.to)
        return Jump(
            leg: leg,
            before: lastStay,
            after: firstStay,
            meters: meters,
            departureAirport: departure?.airport,
            arrivalAirport: arrival?.airport,
            isCertain: isCertain,
            isPossible: isPossible,
            replacedPartIDs: replaced
        )
    }

    /// The timeline already has a flight here: one inside the gap, or the same journey filed
    /// a little to the side of it.
    private static func isRecordedFlight(_ leg: Leg, meters: Double, parts: [YearReviewSource.Part]) -> Bool {
        let day: TimeInterval = 86_400
        return parts.contains { part in
            guard part.isFlight, part.start < leg.end.addingTimeInterval(day), part.end > leg.start.addingTimeInterval(-day) else {
                return false
            }
            if part.meters >= meters / 3, covers(leg, part) { return true }
            guard let from = part.startCoordinate, let to = part.endCoordinate else { return false }
            return distance(from, leg.from) <= sameAreaMeters && distance(to, leg.to) <= sameAreaMeters
        }
    }

    /// At least half of the trip lies in the gap, give or take an hour at each end.
    private static func covers(_ leg: Leg, _ part: YearReviewSource.Part) -> Bool {
        let from = max(part.start, leg.start.addingTimeInterval(-3600))
        let to = min(part.end, leg.end.addingTimeInterval(3600))
        guard to >= from else { return false }
        return to.timeIntervalSince(from) >= part.end.timeIntervalSince(part.start) / 2
    }

    private static func airportSeen(
        in stays: [YearReviewSource.Stay],
        from: Date,
        to: Date,
        airports: AirportIndex?
    ) -> (airport: AirportIndex.Airport, meters: Double)? {
        guard let airports else { return nil }
        var best: (airport: AirportIndex.Airport, meters: Double)?
        for stay in stays where stay.arrival <= to && (stay.departure ?? stay.arrival) >= from {
            guard let coordinate = stay.coordinate,
                  let airport = airports.nearest(to: coordinate, within: nearAirportMeters),
                  // One without scheduled flights is a strip beside somebody's house.
                  airport.sizeClass <= 2 else { continue }
            let meters = distance(coordinate, airport.coordinate)
            if meters < (best?.meters ?? .infinity) { best = (airport, meters) }
        }
        return best
    }

    // MARK: Writing it down

    private static func flight(
        for jump: Jump,
        legs: [Leg],
        calendar: Calendar,
        airports: AirportIndex?
    ) -> YearReviewInferredFlight? {
        guard jump.isCertain || jump.isPossible else { return nil }
        let from = jump.departureAirport?.coordinate
            ?? airportUsed(near: jump.leg.from, around: jump.leg.start, legs: legs, airports: airports) ?? jump.leg.from
        let to = jump.arrivalAirport?.coordinate
            ?? airportUsed(near: jump.leg.to, around: jump.leg.end, legs: legs, airports: airports) ?? jump.leg.to

        // The flight itself, without the hours before and after it. Seen at the airport, it
        // left then, or had just landed; with neither end known it goes in the middle.
        let length = distance(from, to) / YearReviewTuning.cruiseSpeed + YearReviewTuning.groundTimePerFlight
        var start = jump.leg.start.addingTimeInterval((jump.gap - length) / 2)
        if jump.gap <= length || (jump.departureAirport == nil && jump.arrivalAirport != nil) {
            start = jump.leg.end.addingTimeInterval(-length)
        } else if jump.departureAirport != nil {
            start = jump.leg.start
        }
        let zone = PlaceTimeZone.timeZone(at: jump.leg.from)
        let day = zone.map { PlaceClock.calendarDate(of: start, in: $0, on: calendar) } ?? calendar.startOfDay(for: start)

        let before = VisitGeography.resolve(jump.before.visitRecord)
        let after = VisitGeography.resolve(jump.after.visitRecord)
        let part = YearReviewSource.Part(
            moveID: stableID(for: jump, airports: airports),
            dayStart: day,
            start: start,
            end: start.addingTimeInterval(length),
            meters: distance(from, to),
            modeRaw: TransportMode.plane.rawValue,
            startLatitude: from.latitude,
            startLongitude: from.longitude,
            startName: jump.before.name,
            startCityName: before.cityName,
            startCountryCode: before.countryCode,
            endLatitude: to.latitude,
            endLongitude: to.longitude,
            endName: jump.after.name,
            endCityName: after.cityName,
            endCountryCode: after.countryCode,
            timeZone: zone
        )
        return YearReviewInferredFlight(part: part, isCertain: jump.isCertain, replacedPartIDs: jump.replacedPartIDs)
    }

    /// A city with two airports: the one the nearest flight in time was seen to use, so a
    /// trip out of one is not a trip home to the other.
    private static func airportUsed(
        near coordinate: CLLocationCoordinate2D,
        around date: Date,
        legs: [Leg],
        airports: AirportIndex?
    ) -> CLLocationCoordinate2D? {
        guard let airports else { return nil }
        var best: (away: TimeInterval, coordinate: CLLocationCoordinate2D)?
        for leg in legs {
            for (end, moment) in [(leg.from, leg.start), (leg.to, leg.end)] {
                let away = abs(moment.timeIntervalSince(date))
                guard away > 0, away <= longestTimeAway, away < (best?.away ?? .infinity),
                      distance(end, coordinate) <= YearReviewTuning.airportNamingReach,
                      let airport = airports.nearest(to: end, within: nearAirportMeters), airport.sizeClass <= 2 else { continue }
                best = (away, airport.coordinate)
            }
        }
        return best?.coordinate
    }

    /// The same from run to run, and after the stays around it were rebuilt: made from the
    /// day the person was last seen and the airports nearest to both ends, not from row ids.
    private static func stableID(for jump: Jump, airports: AirportIndex?) -> UUID {
        func name(_ coordinate: CLLocationCoordinate2D) -> String {
            airports?.nearest(to: coordinate, within: YearReviewTuning.airportNamingReach)?.code
                ?? "\(Int(coordinate.latitude.rounded())),\(Int(coordinate.longitude.rounded()))"
        }
        let day = Int((jump.leg.start.timeIntervalSince1970 / 86_400).rounded(.down))
        let digest = SHA256.hash(data: Data("flight-gap|\(day)|\(name(jump.leg.from))|\(name(jump.leg.to))".utf8))
        let bytes = Array(digest.prefix(16))
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        LocationLogGeometry.distance(from: a, to: b)
    }
}

extension YearReviewSource.Stay {
    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        return PlaceTimeZone.isUsable(coordinate) ? coordinate : nil
    }
}
