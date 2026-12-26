import CoreLocation
import SwiftData
import XCTest
@testable import Moves

/// Flights worked out from the stays on both sides of a gap. The airports are real; the
/// trips are invented.
final class YearReviewFlightGapsTests: XCTestCase {
    private typealias Fixture = YearReviewFixture
    private typealias Spot = (latitude: Double, longitude: Double)

    private let airports = AirportIndex(airports: [
        .init(code: "LHR", name: "Heathrow", city: "London", countryCode: "GB", latitude: 51.4707, longitude: -0.4599),
        .init(code: "LGW", name: "Gatwick", city: "London", countryCode: "GB", latitude: 51.1481, longitude: -0.1903),
        .init(code: "JFK", name: "Kennedy", city: "New York", countryCode: "US", latitude: 40.6394, longitude: -73.7793),
        .init(code: "MAD", name: "Barajas", city: "Madrid", countryCode: "ES", latitude: 40.4934, longitude: -3.5722),
        .init(code: "NCE", name: "Cote d'Azur", city: "Nice", countryCode: "FR", latitude: 43.6584, longitude: 7.2159),
        .init(code: "KEF", name: "Keflavik", city: "Reykjavik", countryCode: "IS", latitude: 63.985, longitude: -22.6056)
    ])

    private let london: Spot = (51.51, -0.12)
    private let heathrow: Spot = (51.47, -0.455)
    private let newYork: Spot = (40.75, -73.99)
    private let madrid: Spot = (40.42, -3.70)
    private let barajas: Spot = (40.494, -3.575)
    private let nice: Spot = (43.70, 7.27)
    private let niceAirport: Spot = (43.66, 7.214)
    private let keflavik: Spot = (63.984, -22.62)

    /// A stay from hour `from` to hour `to`, counted from midnight on April 1.
    private func stay(_ spot: Spot, _ from: Double, _ to: Double) -> YearReviewSource.Stay {
        let start = Fixture.date(2026, 4, 1)
        let arrival = start.addingTimeInterval(from * 3600)
        return YearReviewSource.Stay(
            dayStart: Fixture.calendar.startOfDay(for: arrival), arrival: arrival,
            departure: start.addingTimeInterval(to * 3600), latitude: spot.latitude, longitude: spot.longitude
        )
    }

    private func trip(
        _ mode: TransportMode, _ from: Spot, _ to: Spot, _ start: Double, _ end: Double, meters: Double? = nil
    ) -> YearReviewSource.Part {
        let length = LocationLogGeometry.distance(
            from: .init(latitude: from.latitude, longitude: from.longitude),
            to: .init(latitude: to.latitude, longitude: to.longitude))
        var part = Fixture.part(
            mode, start: Fixture.date(2026, 4, 1).addingTimeInterval(start * 3600), hours: end - start, meters: meters ?? length)
        part.startLatitude = from.latitude
        part.startLongitude = from.longitude
        part.endLatitude = to.latitude
        part.endLongitude = to.longitude
        return part
    }

    private func found(
        _ stays: [YearReviewSource.Stay], _ parts: [YearReviewSource.Part] = []
    ) -> [YearReviewInferredFlight] {
        YearReviewFlightGaps.flights(in: Fixture.source(parts: parts, stays: stays), airports: airports)
    }

    private func routes(_ flights: [YearReviewInferredFlight], certain: Bool = true) -> [String] {
        flights.filter { $0.isCertain == certain }.map { flight in
            [flight.part.startCoordinate, flight.part.endCoordinate]
                .map { $0.flatMap { airports.nearest(to: $0, within: 80_000)?.code } ?? "?" }.joined(separator: "-")
        }
    }

    private func stats(
        _ stays: [YearReviewSource.Stay], _ parts: [YearReviewSource.Part] = [],
        ledger: [ConfirmedFlight] = [], answers: YearReviewAnswers = YearReviewAnswers(year: 2026)
    ) -> YearReviewStats {
        YearReviewStatsBuilder.build(
            source: Fixture.source(parts: parts, stays: stays), flights: ledger, answers: answers,
            now: Fixture.afterTheYear, airports: airports)
    }

    private func candidates(
        _ stays: [YearReviewSource.Stay], _ parts: [YearReviewSource.Part] = [], ledger: [ConfirmedFlight] = []
    ) -> [YearReviewQuestion.FlightCandidate] {
        let questions = YearReviewQuestionBuilder.build(
            source: Fixture.source(parts: parts, stays: stays), flights: ledger, answers: YearReviewAnswers(year: 2026),
            now: Fixture.afterTheYear, airports: airports)
        for question in questions {
            if case .flights(let candidates) = question.kind { return candidates }
        }
        return []
    }

    // MARK: What makes a flight

    /// A day without photos after a long flight: 5,570 km in 27 hours is only 206 km/h.
    func testALongHaulWithADayOfSilenceIsAFlight() throws {
        let flights = found([stay(london, 0, 12), stay(newYork, 39, 60)])
        XCTAssertEqual(routes(flights), ["LHR-JFK"])
        let part = try XCTUnwrap(flights.first).part
        // The flight without the waiting: under eight hours, in the middle of the gap.
        XCTAssertEqual(part.duration, 7.2 * 3600, accuracy: 0.4 * 3600)
        XCTAssertEqual(part.start.timeIntervalSince(Fixture.date(2026, 4, 1)), 21.9 * 3600, accuracy: 0.4 * 3600)
        XCTAssertEqual(part.meters, 5_540_000, accuracy: 60_000)
    }

    func testSomeoneSeenAtTheAirportFlew() throws {
        // 1,250 km in 20 hours could be a drive, but the last stop was the terminal.
        let out = found([stay(london, 0, 8), stay(heathrow, 9, 10), stay(madrid, 30, 60)])
        XCTAssertEqual(routes(out), ["LHR-MAD"])
        // It left then, not in the middle of the gap.
        XCTAssertEqual(try XCTUnwrap(out.first).part.start, Fixture.date(2026, 4, 1, 10))

        let landed = found([stay(london, 0, 8), stay(barajas, 28, 28.2), stay(madrid, 30, 60)])
        XCTAssertEqual(routes(landed), ["LHR-MAD"])
        XCTAssertEqual(try XCTUnwrap(landed.first).part.end, Fixture.date(2026, 4, 2, 4))
    }

    func testWhoFlewOutFliesHome() {
        let stays = [stay(london, 0, 8), stay(madrid, 14, 60), stay(london, 80, 120)]
        // 63 km/h on the way home is any drive, unless the way there was a flight.
        XCTAssertEqual(routes(found(stays)), [])
        XCTAssertEqual(routes(found(stays, [trip(.plane, london, madrid, 8.5, 11)])), ["MAD-LHR"])
        // Or the other way round: home by plane, so out by plane.
        let back = [stay(london, 0, 8), stay(madrid, 28, 60), stay(london, 64, 120)]
        XCTAssertEqual(routes(found(back)), ["LHR-MAD", "MAD-LHR"])
    }

    /// The camera's clock was hours off at one end, so the two stops are too close in time.
    func testARealJumpWithAWrongClockIsAFlight() throws {
        let flights = found([stay(london, 0, 40), stay(newYork, 41, 80)])
        XCTAssertEqual(routes(flights), ["LHR-JFK"])
        // As long as the flight takes, landing when the person was first seen there.
        let part = try XCTUnwrap(flights.first).part
        XCTAssertEqual(part.end, Fixture.date(2026, 4, 2, 17))
        XCTAssertGreaterThan(part.duration, 6 * 3600)
    }

    func testTheCityWithTwoAirportsUsesTheOneSeen() {
        let gatwick: Spot = (51.15, -0.185)
        // Out of Gatwick; home the first stop is closer to Heathrow.
        let flights = found([
            stay(gatwick, 0, 2), stay(newYork, 12, 60), stay((51.47, -0.30), 85, 120)
        ])
        XCTAssertEqual(routes(flights), ["LGW-JFK", "JFK-LGW"])
    }

    // MARK: What does not

    func testDrivesTrainsAndShortHopsAreNotFlights() {
        // Nice to Madrid by car, recorded as such, with a stop at the airport's doors.
        let recorded = found([stay(niceAirport, 0, 2), stay(madrid, 16, 40)], [trip(.automotive, niceAirport, madrid, 2, 16)])
        XCTAssertTrue(recorded.isEmpty)
        // A fast train: 950 km in five hours. Offered, switched off.
        let train = found([stay(nice, 0, 8), stay(madrid, 13, 40)])
        XCTAssertEqual(routes(train), [])
        XCTAssertEqual(routes(train, certain: false), ["NCE-MAD"])
        // Too near to say anything about, however fast it looks.
        XCTAssertTrue(found([stay(london, 0, 8), stay((53.48, -2.24), 8.5, 40)]).isEmpty)
    }

    /// A photo with somebody else's place in it puts the person across the ocean for a minute.
    func testASingleWrongPlaceIsNotTwoFlights() {
        XCTAssertTrue(found([stay(london, 0, 20), stay(newYork, 21, 21.1), stay(london, 22, 60)]).isEmpty)
        // Possible one way, but not there and back.
        XCTAssertTrue(found([stay(london, 0, 20), stay(newYork, 27, 27.1), stay(london, 34, 60)]).isEmpty)
        // A day trip by plane there is time for stays.
        XCTAssertEqual(routes(found([stay(london, 0, 7), stay(barajas, 10, 11), stay(madrid, 12, 18), stay(london, 23, 60)])),
                       ["LHR-MAD", "MAD-LHR"])
    }

    func testAPhoneOffForDaysIsOnlyAskedAbout() {
        let flights = found([stay(london, 0, 12), stay(newYork, 160, 200)])
        XCTAssertEqual(routes(flights), [])
        XCTAssertEqual(routes(flights, certain: false), ["LHR-JFK"])
        XCTAssertTrue(found([stay(london, 0, 12), stay(newYork, 600, 700)]).isEmpty)
    }

    func testAChosenWayOfTravelIsNeverQuestioned() {
        var ferry = trip(.boat, london, newYork, 12, 39)
        ferry.modeSourceRaw = TransportModeSource.user.rawValue
        XCTAssertTrue(found([stay(london, 0, 12), stay(newYork, 39, 60)], [ferry]).isEmpty)

        var source = Fixture.source(stays: [stay(london, 0, 12), stay(newYork, 39, 60)])
        source.infersFlights = false
        XCTAssertTrue(YearReviewFlightGaps.flights(in: source, airports: airports).isEmpty)
    }

    // MARK: No double counting

    func testARecordedFlightIsNotFoundAgain() {
        let stays = [stay(london, 0, 12), stay(newYork, 20, 60)]
        XCTAssertTrue(found(stays, [trip(.plane, london, newYork, 12, 20)]).isEmpty)
        // Filed beside the gap: a stray stop came after take-off.
        XCTAssertTrue(found([stay(london, 0, 12), stay(london, 12.9, 13), stay(newYork, 20, 60)],
                            [trip(.plane, london, newYork, 4, 12.5)]).isEmpty)
    }

    func testAFlightStoredAsAWalkLeavesTheGround() throws {
        let stays = [stay(london, 0, 12), stay(newYork, 20, 60)]
        let walk = trip(.walking, london, newYork, 12, 20)
        let around = trip(.walking, newYork, newYork, 21, 22, meters: 4_000)

        let result = stats(stays, [walk, around])
        XCTAssertEqual(result.air.flights.count, 1)
        XCTAssertEqual(result.groundMeters, 4_000, accuracy: 0.1)

        // "That was no flight" puts the trip back where the timeline has it.
        var answers = YearReviewAnswers(year: 2026)
        answers.flights[try XCTUnwrap(candidates(stays, [walk, around]).first).id] = false
        let refused = stats(stays, [walk, around], answers: answers)
        XCTAssertTrue(refused.air.flights.isEmpty)
        XCTAssertEqual(refused.groundMeters, walk.meters + 4_000, accuracy: 0.1)
    }

    func testAConfirmationTakesTheGapInsteadOfAddingToIt() {
        let stays = [stay(london, 0, 12), stay(newYork, 39, 60), stay(london, 90, 120)]
        let entry = ConfirmedFlight(date: "2026-04-01", flight: "XX 1", airline: nil, from: "LHR", to: "JFK",
                                    departLocal: nil, arriveLocal: nil, status: nil)
        let result = stats(stays, ledger: [entry])
        XCTAssertEqual(result.air.flights.map(\.source), [.ledger])
        XCTAssertEqual(result.confidence.ledgerOnlyFlightCount, 0)
        // The way back is in no confirmation: asked about, not counted.
        XCTAssertEqual(candidates(stays, ledger: [entry]).map(\.countedByDefault), [false])
    }

    // MARK: Asking

    func testFoundFlightsAreAskedAboutAndRememberTheAnswer() throws {
        let stays = [stay(london, 0, 12), stay(newYork, 39, 60), stay(nice, 100, 160), stay(madrid, 165, 200)]
        let asked = candidates(stays)
        XCTAssertEqual(asked.map(\.flight.from.code), ["LHR", "JFK", "NCE"])
        XCTAssertEqual(asked.map(\.countedByDefault), [true, true, false])
        XCTAssertTrue(asked.allSatisfy { $0.note != nil && $0.flight.source == .inferred })

        let before = stats(stays)
        XCTAssertEqual(before.air.flights.count, 2)
        XCTAssertEqual(before.confidence.uncheckedFlightCount, 2)

        var answers = YearReviewAnswers(year: 2026)
        answers.flights = [asked[1].id: false, asked[2].id: true]
        // The stays were rebuilt since, with new ids and one more of them.
        let rebuilt = [stay(london, 0, 6), stay(london, 7, 12), stay(newYork, 39, 60), stay(nice, 100, 160), stay(madrid, 165, 200)]
        let after = stats(rebuilt, answers: answers)
        XCTAssertEqual(after.air.flights.map(\.id), [asked[0].id, asked[2].id])
        XCTAssertEqual(after.air.flights.map(\.source), [.inferred, .confirmedByPerson])
    }

    func testAStopoverOnTheWayIsTwoFlights() {
        let flights = found([stay(london, 0, 12), stay(keflavik, 18, 18.5), stay(newYork, 36, 60)])
        XCTAssertEqual(routes(flights), ["LHR-KEF", "KEF-JFK"])
    }

    // MARK: A real store

    /// Lists the flights of a store copy, year by year, for a look by eye. The copy and the
    /// list are private: name a folder outside the repository.
    /// `TEST_RUNNER_MOVES_FLIGHTS_STORE=<default.store> TEST_RUNNER_MOVES_FLIGHTS_OUT=<folder>`,
    /// and optionally `TEST_RUNNER_MOVES_FLIGHTS_LEDGER=<confirmations.json>`.
    func testListTheFlightsOfAStoreCopy() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["MOVES_FLIGHTS_STORE"], let out = environment["MOVES_FLIGHTS_OUT"],
              FileManager.default.fileExists(atPath: path) else {
            throw XCTSkip("Set MOVES_FLIGHTS_STORE to a copy of default.store and MOVES_FLIGHTS_OUT to a folder")
        }
        let schema = Schema(MovesTimelineSchema.models)
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, url: URL(fileURLWithPath: path), cloudKitDatabase: .none)])
        let format = Date.ISO8601FormatStyle(timeZone: TimeZone(secondsFromGMT: 0)!).year().month().day().time(includingFractionalSeconds: false)
        var lines: [String] = []
        for year in 2010...2026 {
            let source = try YearReviewSourceLoader.load(from: container, year: year)
            let answers = YearReviewAnswers(year: year)
            let started = ContinuousClock.now
            let stats = YearReviewStatsBuilder.build(source: source, flights: [], answers: answers)
            let took = ContinuousClock.now - started
            let analysis = YearReviewAnalysis(source: source, answers: answers, now: .now, airports: .bundled)
            let gaps = Dictionary(uniqueKeysWithValues: analysis.inferredFlights.map {
                (YearReviewFlights.candidateID(for: $0.part), $0)
            })
            lines.append("== \(year): \(stats.air.flights.count) flights, \(Int(stats.air.meters / 1000)) km, "
                + "\(gaps.values.filter(\.isCertain).count) worked out, ground \(Int(stats.groundMeters / 1000)) km, \(took)")
            let resolution = YearReviewFlights.resolve(
                planeParts: analysis.planeParts, inferred: analysis.inferredFlights, ledger: [], year: year,
                answers: answers, now: .now, airports: .bundled)
            for candidate in resolution.candidates {
                let flight = candidate.flight
                let kind = gaps[candidate.id].map { $0.isCertain ? "WORKED OUT" : "maybe" } ?? "recorded"
                lines.append("\(flight.departure.formatted(format)) \(flight.from.code ?? flight.from.name)-\(flight.to.code ?? flight.to.name) "
                    + "\(Int(flight.meters / 1000)) km \(kind) replaces \(gaps[candidate.id]?.replacedPartIDs.count ?? 0)")
            }

            // The same year with a file of confirmations, read as the app reads it.
            let folder = URL(fileURLWithPath: out).appendingPathComponent("YearReview", isDirectory: true)
            if let file = environment["MOVES_FLIGHTS_LEDGER"] {
                try ConfirmedFlightStore.importLedger(at: URL(fileURLWithPath: file), directory: folder)
            }
            let ledger = ConfirmedFlightStore.flights(year: year, directory: folder)
            guard !ledger.isEmpty else { continue }
            let confirmed = YearReviewStatsBuilder.build(source: source, flights: ledger, answers: answers)
            lines.append("-- with \(ledger.count) confirmations: \(confirmed.air.flights.count) flights, "
                + "\(Int(confirmed.air.meters / 1000)) km, \(confirmed.confidence.ledgerOnlyFlightCount) not in the timeline, "
                + "\(confirmed.confidence.uncheckedFlightCount) not in the confirmations")
            for flight in confirmed.air.flights {
                lines.append("\(flight.departure.formatted(format)) \(flight.from.code ?? "?")-\(flight.to.code ?? "?") "
                    + "\(Int(flight.meters / 1000)) km \(flight.flightNumber ?? "-") \(flight.source)")
            }
        }
        try lines.joined(separator: "\n").write(
            to: URL(fileURLWithPath: out).appendingPathComponent("flights-found.txt"), atomically: true, encoding: .utf8)
    }
}
