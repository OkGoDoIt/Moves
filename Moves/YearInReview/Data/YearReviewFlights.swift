import CoreLocation
import Foundation

/// Which flights the year counts, and which ones are worth asking about.
///
/// The timeline knows a flight only as a fast, long trip, or as a jump between two stays
/// (`YearReviewFlightGaps`); a ledger of airline confirmations knows the airports and the flight number but not what the phone saw.
/// When a ledger is there it is the better record: its flights are the ones counted, and
/// a recorded flight that matches none of them is asked about instead of counted.
struct YearReviewFlightResolution {
    struct Counted: Equatable {
        var flight: YearReviewStats.Flight
        var seconds: TimeInterval
    }

    /// Flights counted, in order of departure.
    var counted: [Counted] = []
    /// Recorded flights the person can switch on or off. Empty when there is nothing to ask.
    var candidates: [YearReviewQuestion.FlightCandidate] = []
    /// Share of the year's air distance that rests on recorded flights nothing but the
    /// person's answer vouches for. An answer leaves it as it was, so the question keeps
    /// its place when it is asked again.
    var questionImpact = 0.0
    /// Recorded flights that neither the ledger nor the person has confirmed.
    var uncheckedCount = 0
    /// Ledger flights with no trip in the timeline.
    var ledgerOnlyCount = 0
    /// A ledger covers this year, so recorded flights are compared against it.
    var usesLedger = false

    var meters: Double { counted.reduce(0) { $0 + $1.flight.meters } }
    var seconds: TimeInterval { counted.reduce(0) { $0 + $1.seconds } }
}

enum YearReviewFlights {
    private struct LedgerEntry {
        var flight: ConfirmedFlight
        var midnightUTC: Date
        var from: AirportIndex.Airport?
        var to: AirportIndex.Airport?
        /// Best guess at the moment of departure.
        var reference: Date
    }

    static func resolve(
        planeParts recorded: [YearReviewSource.Part],
        inferred: [YearReviewInferredFlight] = [],
        ledger: [ConfirmedFlight],
        year: Int,
        answers: YearReviewAnswers,
        now: Date,
        airports: AirportIndex?
    ) -> YearReviewFlightResolution {
        let entries = ledgerEntries(ledger, year: year, now: now, airports: airports)
        let usesLedger = !entries.isEmpty
        let planeParts = recorded + inferred.map(\.part)
        var result = YearReviewFlightResolution()
        result.usesLedger = usesLedger

        // Ledger flight ↔ recorded flight, each used once: both ends agreeing beats one,
        // then the closest in time.
        var partForEntry: [Int: Int] = [:]
        var usedParts: Set<Int> = []
        for pair in pairs(entries: entries, parts: planeParts) {
            guard partForEntry[pair.entry] == nil, !usedParts.contains(pair.part) else { continue }
            partForEntry[pair.entry] = pair.part
            usedParts.insert(pair.part)
        }

        for (index, entry) in entries.enumerated() {
            let matched = partForEntry[index].map { planeParts[$0] }
            if matched == nil { result.ledgerOnlyCount += 1 }
            result.counted.append(ledgerFlight(entry, matched: matched))
        }

        var doubtedMeters = 0.0
        var uncountedDoubtedMeters = 0.0
        for (index, part) in planeParts.enumerated() where !usedParts.contains(index) {
            let id = candidateID(for: part)
            let answer = answers.flights[id]
            let vouched = part.isConfirmed
            let gap = index >= recorded.count ? inferred[index - recorded.count] : nil
            // With confirmations at hand, a jump that may have been a drive was one.
            if usesLedger, gap?.isCertain == false, answer != true { continue }
            let countedByDefault = usesLedger ? vouched : gap?.isCertain ?? true
            let isCounted = answer ?? countedByDefault
            let source: YearReviewStats.FlightSource = (answer == true || vouched) ? .confirmedByPerson : .inferred
            let flight = timelineFlight(part, id: id, source: source, airports: airports)

            result.candidates.append(YearReviewQuestion.FlightCandidate(
                id: id,
                flight: flight,
                countedByDefault: countedByDefault,
                note: usesLedger ? YearReviewDataCopy.notInLedgerNote
                    : gap.map { $0.isCertain ? YearReviewDataCopy.inferredFlightNote : YearReviewDataCopy.possibleFlightNote }
            ))
            if isCounted {
                result.counted.append(.init(flight: flight, seconds: max(part.duration, 0)))
            }
            if !vouched {
                if answer == nil, isCounted || usesLedger { result.uncheckedCount += 1 }
                doubtedMeters += flight.meters
                if !isCounted { uncountedDoubtedMeters += flight.meters }
            }
        }

        result.counted.sort {
            if $0.flight.departure != $1.flight.departure { return $0.flight.departure < $1.flight.departure }
            return $0.flight.id < $1.flight.id
        }
        result.candidates.sort {
            if $0.flight.departure != $1.flight.departure { return $0.flight.departure < $1.flight.departure }
            return $0.id < $1.id
        }
        // Of everything that is or could be counted, how much the answer decides.
        let possible = result.meters + uncountedDoubtedMeters
        result.questionImpact = doubtedMeters > 0 ? min(doubtedMeters / max(possible, 1), 1) : 0
        return result
    }

    /// The air part of the stats from a resolution.
    static func air(
        _ resolution: YearReviewFlightResolution,
        deltaFraction: Double?
    ) -> YearReviewStats.Air {
        let flights = resolution.counted.map(\.flight)
        return YearReviewStats.Air(
            meters: resolution.meters,
            seconds: resolution.seconds,
            deltaFraction: deltaFraction,
            flights: flights,
            isConfirmed: flights.allSatisfy { $0.source != .inferred },
            topRoute: topRoute(flights)
        )
    }

    /// The pair of places flown between most often, either way; of equals, the longest.
    static func topRoute(_ flights: [YearReviewStats.Flight]) -> YearReviewStats.Route? {
        struct Tally {
            var first: YearReviewStats.Flight
            var count: Int
            var meters: Double
        }
        var tallies: [String: Tally] = [:]
        var order: [String] = []
        for flight in flights {
            let ends = [endpointKey(flight.from), endpointKey(flight.to)].sorted()
            let key = ends.joined(separator: "|")
            if var tally = tallies[key] {
                tally.count += 1
                tally.meters = max(tally.meters, flight.meters)
                tallies[key] = tally
            } else {
                tallies[key] = Tally(first: flight, count: 1, meters: flight.meters)
                order.append(key)
            }
        }
        var best: Tally?
        for key in order {
            guard let tally = tallies[key] else { continue }
            guard let current = best else {
                best = tally
                continue
            }
            if tally.count > current.count || (tally.count == current.count && tally.meters > current.meters) {
                best = tally
            }
        }
        return best.map { YearReviewStats.Route(from: $0.first.from, to: $0.first.to, count: $0.count) }
    }

    static func candidateID(for part: YearReviewSource.Part) -> String {
        "air-\(part.id)"
    }

    // MARK: Ledger

    /// The ledger's flights of the year that have happened: cancelled ones are out, and a
    /// flight dated after today (booked, not flown) is out until its day comes.
    private static func ledgerEntries(
        _ ledger: [ConfirmedFlight],
        year: Int,
        now: Date,
        airports: AirportIndex?
    ) -> [LedgerEntry] {
        var seen: Set<String> = []
        var entries: [LedgerEntry] = []
        for flight in ledger {
            guard !ConfirmedFlightStore.isCancelled(flight),
                  ConfirmedFlightStore.year(of: flight) == year,
                  let midnight = utcMidnight(of: flight.date),
                  midnight <= now,
                  seen.insert(flight.id).inserted else { continue }
            let from = airports?.airport(code: flight.from)
            let to = airports?.airport(code: flight.to)
            var reference = midnight.addingTimeInterval(12 * 3600)
            if let from, let local = localTime(flight.departLocal, at: from.coordinate) {
                reference = local
            }
            entries.append(LedgerEntry(flight: flight, midnightUTC: midnight, from: from, to: to, reference: reference))
        }
        return entries.sorted {
            if $0.reference != $1.reference { return $0.reference < $1.reference }
            return $0.flight.id < $1.flight.id
        }
    }

    private struct Pair {
        var entry: Int
        var part: Int
        var endsMatched: Int
        var timeDistance: TimeInterval
    }

    /// Every ledger flight and recorded flight that could be the same one, likeliest first.
    private static func pairs(entries: [LedgerEntry], parts: [YearReviewSource.Part]) -> [Pair] {
        var pairs: [Pair] = []
        for (entryIndex, entry) in entries.enumerated() {
            for (partIndex, part) in parts.enumerated() {
                let offset = part.start.timeIntervalSince(entry.midnightUTC)
                guard offset >= -YearReviewTuning.ledgerWindowBefore,
                      offset <= YearReviewTuning.ledgerWindowAfter else { continue }
                // Either end is enough: phones often lose the fix at one of them.
                var endsMatched = 0
                if let from = entry.from, let start = part.startCoordinate,
                   LocationLogGeometry.distance(from: start, to: from.coordinate) <= YearReviewTuning.ledgerEndpointReach {
                    endsMatched += 1
                }
                if let to = entry.to, let end = part.endCoordinate,
                   LocationLogGeometry.distance(from: end, to: to.coordinate) <= YearReviewTuning.ledgerEndpointReach {
                    endsMatched += 1
                }
                guard endsMatched > 0 else { continue }
                pairs.append(Pair(
                    entry: entryIndex,
                    part: partIndex,
                    endsMatched: endsMatched,
                    timeDistance: abs(part.start.timeIntervalSince(entry.reference))
                ))
            }
        }
        return pairs.sorted {
            if $0.endsMatched != $1.endsMatched { return $0.endsMatched > $1.endsMatched }
            if $0.timeDistance != $1.timeDistance { return $0.timeDistance < $1.timeDistance }
            if $0.entry != $1.entry { return $0.entry < $1.entry }
            return $0.part < $1.part
        }
    }

    private static func ledgerFlight(
        _ entry: LedgerEntry,
        matched: YearReviewSource.Part?
    ) -> YearReviewFlightResolution.Counted {
        var meters = 0.0
        if let from = entry.from, let to = entry.to {
            meters = LocationLogGeometry.distance(from: from.coordinate, to: to.coordinate)
        } else if let matched {
            meters = max(matched.meters, 0)
        }
        var seconds = meters / YearReviewTuning.cruiseSpeed + YearReviewTuning.groundTimePerFlight
        if let matched, matched.duration > 0 { seconds = matched.duration }
        let departure = matched?.start ?? entry.reference
        let arrival = matched?.end ?? departure.addingTimeInterval(seconds)
        let flightNumber = entry.flight.flight?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let flight = YearReviewStats.Flight(
            id: entry.flight.id,
            departure: departure,
            arrival: arrival,
            from: endpoint(entry.from, code: entry.flight.from, fallback: matched?.startCoordinate),
            to: endpoint(entry.to, code: entry.flight.to, fallback: matched?.endCoordinate),
            meters: meters,
            flightNumber: flightNumber.isEmpty ? nil : flightNumber,
            source: .ledger
        )
        return .init(flight: flight, seconds: seconds)
    }

    private static func endpoint(
        _ airport: AirportIndex.Airport?,
        code: String,
        fallback: CLLocationCoordinate2D?
    ) -> YearReviewStats.Endpoint {
        if let airport {
            return YearReviewStats.Endpoint(
                code: airport.code,
                name: airport.displayName,
                latitude: airport.latitude,
                longitude: airport.longitude,
                countryCode: airport.countryCode.isEmpty ? nil : airport.countryCode
            )
        }
        // An airport the table does not know: the code is all there is to show.
        return YearReviewStats.Endpoint(
            code: code,
            name: code,
            latitude: fallback?.latitude ?? 0,
            longitude: fallback?.longitude ?? 0,
            countryCode: nil
        )
    }

    // MARK: Recorded flights

    private static func timelineFlight(
        _ part: YearReviewSource.Part,
        id: String,
        source: YearReviewStats.FlightSource,
        airports: AirportIndex?
    ) -> YearReviewStats.Flight {
        var meters = max(part.meters, 0)
        if meters <= 0, let start = part.startCoordinate, let end = part.endCoordinate {
            meters = LocationLogGeometry.distance(from: start, to: end)
        }
        return YearReviewStats.Flight(
            id: id,
            departure: part.start,
            arrival: part.end,
            from: endpoint(
                at: part.startCoordinate,
                cityName: part.startCityName,
                placeName: part.startName,
                countryCode: part.startCountryCode,
                airports: airports
            ),
            to: endpoint(
                at: part.endCoordinate,
                cityName: part.endCityName,
                placeName: part.endName,
                countryCode: part.endCountryCode,
                airports: airports
            ),
            meters: meters,
            flightNumber: nil,
            source: source
        )
    }

    /// An end of a recorded flight: the airport it is next to, else the city of the stay.
    private static func endpoint(
        at coordinate: CLLocationCoordinate2D?,
        cityName: String?,
        placeName: String?,
        countryCode: String?,
        airports: AirportIndex?
    ) -> YearReviewStats.Endpoint {
        if let coordinate,
           let airport = airports?.nearest(to: coordinate, within: YearReviewTuning.airportNamingReach) {
            return YearReviewStats.Endpoint(
                code: airport.code,
                name: airport.displayName,
                latitude: airport.latitude,
                longitude: airport.longitude,
                countryCode: airport.countryCode.isEmpty ? countryCode : airport.countryCode
            )
        }
        let name = firstNonEmpty(cityName, placeName) ?? YearReviewDataCopy.unknownPlace
        return YearReviewStats.Endpoint(
            code: nil,
            name: name,
            latitude: coordinate?.latitude ?? 0,
            longitude: coordinate?.longitude ?? 0,
            countryCode: YearReviewAnalysis.countryCode(countryCode)
        )
    }

    private static func endpointKey(_ endpoint: YearReviewStats.Endpoint) -> String {
        if let code = endpoint.code, !code.isEmpty { return code }
        return endpoint.name
    }

    private static func firstNonEmpty(_ values: String?...) -> String? {
        for value in values {
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    // MARK: Ledger dates

    /// Midnight UTC of a ledger date ("2026-03-14").
    static func utcMidnight(of date: String) -> Date? {
        let parts = date.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// A ledger's wall-clock time ("2026-03-14T11:05") read on the clock at `coordinate`.
    static func localTime(_ text: String?, at coordinate: CLLocationCoordinate2D) -> Date? {
        guard let text, let zone = PlaceTimeZone.timeZone(at: coordinate) else { return nil }
        let pieces = text.split(whereSeparator: { $0 == "T" || $0 == " " })
        guard pieces.count == 2 else { return nil }
        let day = pieces[0].split(separator: "-").compactMap { Int($0) }
        let clock = pieces[1].split(separator: ":").compactMap { Int($0.prefix(2)) }
        guard day.count == 3, clock.count >= 2 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(
            year: day[0], month: day[1], day: day[2], hour: clock[0], minute: clock[1]
        ))
    }
}
