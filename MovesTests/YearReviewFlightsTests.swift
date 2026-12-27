import CoreLocation
import XCTest
@testable import Moves

/// Flights: the ledger of confirmations against what the timeline recorded. The airports
/// are real; every flight, date and flight number here is invented.
final class YearReviewFlightsTests: XCTestCase {
    private typealias Fixture = YearReviewFixture

    private let airports = AirportIndex(airports: [
        .init(code: "SGN", name: "Tan Son Nhat International Airport", city: "Ho Chi Minh City", countryCode: "VN", latitude: 10.8188, longitude: 106.652),
        .init(code: "DLI", name: "Lien Khuong Airport", city: "Da Lat", countryCode: "VN", latitude: 11.7506, longitude: 108.367, sizeClass: 2),
        .init(code: "TPE", name: "Taiwan Taoyuan International Airport", city: "Taoyuan", countryCode: "TW", latitude: 25.0777, longitude: 121.233),
        .init(code: "SFO", name: "San Francisco International Airport", city: "San Francisco", countryCode: "US", latitude: 37.6198, longitude: -122.3748)
    ])

    private let saigon = (latitude: 10.80, longitude: 106.66)
    private let daLat = (latitude: 11.76, longitude: 108.38)
    private let taoyuan = (latitude: 25.08, longitude: 121.24)
    private let sanFrancisco = (latitude: 37.62, longitude: -122.38)

    private func flight(
        start: Date,
        hours: Double,
        meters: Double,
        from: (latitude: Double, longitude: Double)?,
        to: (latitude: Double, longitude: Double)?
    ) -> YearReviewSource.Part {
        var part = Fixture.part(.plane, start: start, hours: hours, meters: meters, country: nil)
        part.startLatitude = from?.latitude
        part.startLongitude = from?.longitude
        part.endLatitude = to?.latitude
        part.endLongitude = to?.longitude
        return part
    }

    private func confirmed(
        _ date: String,
        _ from: String,
        _ to: String,
        number: String? = nil,
        departLocal: String? = nil,
        status: String? = "flown"
    ) -> ConfirmedFlight {
        ConfirmedFlight(
            date: date,
            flight: number,
            airline: nil,
            from: from,
            to: to,
            departLocal: departLocal,
            arriveLocal: nil,
            status: status
        )
    }

    private func stats(
        _ parts: [YearReviewSource.Part],
        ledger: [ConfirmedFlight] = [],
        answers: YearReviewAnswers = YearReviewAnswers(year: 2026),
        now: Date = YearReviewFixture.afterTheYear
    ) -> YearReviewStats {
        YearReviewStatsBuilder.build(
            source: Fixture.source(parts: parts),
            flights: ledger,
            answers: answers,
            now: now,
            airports: airports
        )
    }

    private func questions(
        _ parts: [YearReviewSource.Part],
        ledger: [ConfirmedFlight] = [],
        answers: YearReviewAnswers = YearReviewAnswers(year: 2026)
    ) -> [YearReviewQuestion] {
        YearReviewQuestionBuilder.build(
            source: Fixture.source(parts: parts),
            flights: ledger,
            answers: answers,
            now: Fixture.afterTheYear,
            airports: airports
        )
    }

    private func flightCandidates(in questions: [YearReviewQuestion]) -> [YearReviewQuestion.FlightCandidate] {
        for question in questions {
            if case .flights(let candidates) = question.kind { return candidates }
        }
        return []
    }

    // MARK: Ledger against the timeline

    func testALedgerFlightTakesTheRecordedFlightsTimes() throws {
        let recorded = flight(start: Fixture.date(2026, 3, 14, 4, 10), hours: 3.25, meters: 2_300_000, from: saigon, to: taoyuan)
        let entry = confirmed("2026-03-14", "SGN", "TPE", number: "XX 101", departLocal: "2026-03-14T11:05")
        let result = stats([recorded], ledger: [entry])

        XCTAssertEqual(result.air.flights.count, 1)
        let counted = try XCTUnwrap(result.air.flights.first)
        XCTAssertEqual(counted.id, entry.id)
        XCTAssertEqual(counted.source, .ledger)
        XCTAssertEqual(counted.flightNumber, "XX 101")
        XCTAssertEqual(counted.from.code, "SGN")
        XCTAssertEqual(counted.from.name, "Ho Chi Minh City")
        XCTAssertEqual(counted.to.code, "TPE")
        XCTAssertEqual(counted.to.countryCode, "TW")
        XCTAssertEqual(counted.departure, recorded.start)
        XCTAssertEqual(counted.arrival, recorded.end)
        // Between the airports, not the recorded path.
        XCTAssertEqual(counted.meters, 2_220_000, accuracy: 60_000)
        XCTAssertEqual(result.air.meters, counted.meters, accuracy: 0.1)
        XCTAssertEqual(result.air.seconds, 3.25 * 3_600, accuracy: 0.1)
        XCTAssertTrue(result.air.isConfirmed)
        XCTAssertNil(result.air.deltaFraction)
        XCTAssertEqual(result.confidence.ledgerOnlyFlightCount, 0)
        XCTAssertEqual(result.confidence.uncheckedFlightCount, 0)
        XCTAssertTrue(flightCandidates(in: questions([recorded], ledger: [entry])).isEmpty)
        // Flights are never ground travel.
        XCTAssertEqual(result.groundMeters, 0)
        XCTAssertTrue(result.modes.isEmpty)
    }

    func testOneEndIsEnoughToMatch() {
        // The phone lost its fix before landing.
        let recorded = flight(start: Fixture.date(2026, 3, 14, 4, 10), hours: 3, meters: 2_000_000, from: saigon, to: nil)
        let result = stats([recorded], ledger: [confirmed("2026-03-14", "SGN", "TPE")])

        XCTAssertEqual(result.air.flights.count, 1)
        XCTAssertEqual(result.confidence.ledgerOnlyFlightCount, 0)
    }

    func testALateEveningDepartureInTheWestStillMatches() {
        // 23:40 in San Francisco on the 14th is 06:40 UTC on the 15th.
        let recorded = flight(start: Fixture.date(2026, 3, 15, 6, 40), hours: 13, meters: 10_400_000, from: sanFrancisco, to: taoyuan)
        let result = stats([recorded], ledger: [confirmed("2026-03-14", "SFO", "TPE", departLocal: "2026-03-14T23:40")])

        XCTAssertEqual(result.air.flights.count, 1)
        XCTAssertEqual(result.air.flights.first?.departure, recorded.start)
        XCTAssertEqual(result.confidence.ledgerOnlyFlightCount, 0)
        XCTAssertEqual(result.confidence.uncheckedFlightCount, 0)
    }

    func testALedgerFlightWithNoRecordedTripIsStillCounted() throws {
        let entry = confirmed("2026-05-02", "TPE", "SFO")
        let result = stats([], ledger: [entry])

        let counted = try XCTUnwrap(result.air.flights.first)
        XCTAssertEqual(counted.source, .ledger)
        XCTAssertEqual(counted.meters, 10_400_000, accuracy: 200_000)
        XCTAssertEqual(
            result.air.seconds,
            counted.meters / YearReviewTuning.cruiseSpeed + YearReviewTuning.groundTimePerFlight,
            accuracy: 1
        )
        XCTAssertNotNil(counted.arrival)
        XCTAssertEqual(result.confidence.ledgerOnlyFlightCount, 1)
        XCTAssertTrue(result.air.isConfirmed)
    }

    func testARecordedFlightTheLedgerLacksIsAskedAboutNotCounted() throws {
        let matched = flight(start: Fixture.date(2026, 3, 14, 4, 10), hours: 3.25, meters: 2_300_000, from: saigon, to: taoyuan)
        let extra = flight(start: Fixture.date(2026, 6, 2, 2, 0), hours: 0.9, meters: 215_000, from: daLat, to: saigon)
        let ledger = [confirmed("2026-03-14", "SGN", "TPE")]

        let before = stats([matched, extra], ledger: ledger)
        XCTAssertEqual(before.air.flights.count, 1)
        XCTAssertEqual(before.confidence.uncheckedFlightCount, 1)
        XCTAssertTrue(before.air.isConfirmed)

        let asked = questions([matched, extra], ledger: ledger)
        let question = try XCTUnwrap(asked.first { $0.id == "flights-2026" })
        let candidate = try XCTUnwrap(flightCandidates(in: asked).first)
        XCTAssertEqual(flightCandidates(in: asked).count, 1)
        XCTAssertEqual(candidate.id, YearReviewFlights.candidateID(for: extra))
        XCTAssertFalse(candidate.countedByDefault)
        XCTAssertNotNil(candidate.note)
        XCTAssertEqual(candidate.flight.from.code, "DLI")
        XCTAssertEqual(candidate.flight.to.code, "SGN")
        let ledgerMeters = try XCTUnwrap(before.air.flights.first).meters
        XCTAssertEqual(question.impact, 215_000 / (ledgerMeters + 215_000), accuracy: 0.0001)

        var answers = YearReviewAnswers(year: 2026)
        answers.flights[candidate.id] = true
        let after = stats([matched, extra], ledger: ledger, answers: answers)
        XCTAssertEqual(after.air.flights.map(\.source), [.ledger, .confirmedByPerson])
        XCTAssertEqual(after.confidence.uncheckedFlightCount, 0)
        XCTAssertTrue(after.air.isConfirmed)
    }

    func testCancelledAndFutureLedgerFlightsAreSkipped() {
        let ledger = [
            confirmed("2026-03-14", "SGN", "TPE", status: "cancelled"),
            confirmed("2026-12-20", "TPE", "SFO", status: "booked_future")
        ]

        let inJune = stats([], ledger: ledger, now: Fixture.date(2026, 6, 1, 12))
        XCTAssertTrue(inJune.air.flights.isEmpty)
        XCTAssertEqual(inJune.air.meters, 0)

        // Once its day has come, the booked flight counts.
        let afterwards = stats([], ledger: ledger)
        XCTAssertEqual(afterwards.air.flights.map(\.to.code), ["SFO"])
    }

    func testConsecutiveLegsAreSeparateFlights() {
        let first = flight(start: Fixture.date(2026, 5, 2, 1, 0), hours: 3.3, meters: 2_300_000, from: saigon, to: taoyuan)
        let second = flight(start: Fixture.date(2026, 5, 2, 7, 0), hours: 11, meters: 10_500_000, from: taoyuan, to: sanFrancisco)
        let ledger = [
            confirmed("2026-05-02", "SGN", "TPE", number: "XX 201"),
            confirmed("2026-05-02", "TPE", "SFO", number: "XX 202")
        ]
        let result = stats([first, second], ledger: ledger)

        XCTAssertEqual(result.air.flights.map(\.flightNumber), ["XX 201", "XX 202"])
        XCTAssertEqual(result.air.flights.map(\.departure), [first.start, second.start])
        XCTAssertEqual(result.confidence.ledgerOnlyFlightCount, 0)
        XCTAssertEqual(result.confidence.uncheckedFlightCount, 0)
    }

    // MARK: Without a ledger

    func testWithoutALedgerEveryRecordedFlightCountsAsInferred() throws {
        let out = flight(start: Fixture.date(2026, 3, 14, 4, 10), hours: 3.25, meters: 2_300_000, from: saigon, to: taoyuan)
        var back = flight(start: Fixture.date(2026, 3, 20, 9, 0), hours: 3.5, meters: 2_250_000, from: taoyuan, to: saigon)
        let before = stats([out, back])

        XCTAssertEqual(before.air.flights.map(\.source), [.inferred, .inferred])
        XCTAssertFalse(before.air.isConfirmed)
        XCTAssertEqual(before.air.meters, 4_550_000, accuracy: 0.1)
        XCTAssertEqual(before.air.flights.first?.from.code, "SGN")
        XCTAssertEqual(before.confidence.uncheckedFlightCount, 2)
        let route = try XCTUnwrap(before.air.topRoute)
        XCTAssertEqual(route.count, 2)
        XCTAssertEqual(Set([route.from.code, route.to.code]), ["SGN", "TPE"])

        let asked = questions([out, back])
        XCTAssertEqual(asked.first?.id, "flights-2026")
        XCTAssertEqual(asked.first?.impact ?? 0, 1, accuracy: 0.0001)
        let candidates = flightCandidates(in: asked)
        XCTAssertEqual(candidates.count, 2)
        XCTAssertTrue(candidates.allSatisfy(\.countedByDefault))
        XCTAssertTrue(candidates.allSatisfy { $0.note == nil })

        // Yes to one, no to the other.
        var answers = YearReviewAnswers(year: 2026)
        answers.flights[YearReviewFlights.candidateID(for: out)] = true
        answers.flights[YearReviewFlights.candidateID(for: back)] = false
        let after = stats([out, back], answers: answers)
        XCTAssertEqual(after.air.flights.map(\.source), [.confirmedByPerson])
        XCTAssertTrue(after.air.isConfirmed)
        XCTAssertEqual(after.confidence.uncheckedFlightCount, 0)

        // A flight the person marked as one in the timeline needs no yes.
        back.modeSourceRaw = TransportModeSource.user.rawValue
        XCTAssertEqual(stats([out, back]).air.flights.map(\.source), [.inferred, .confirmedByPerson])
    }

    func testAnEndWithNoAirportNearbyTakesTheStaysCity() throws {
        var hop = flight(
            start: Fixture.date(2026, 7, 1, 3, 0), hours: 1, meters: 400_000,
            from: (latitude: 16.07, longitude: 108.22), to: saigon
        )
        hop.startCityName = "Da Nang"
        hop.startCountryCode = "VN"
        let counted = try XCTUnwrap(stats([hop]).air.flights.first)

        XCTAssertNil(counted.from.code)
        XCTAssertEqual(counted.from.name, "Da Nang")
        XCTAssertEqual(counted.from.countryCode, "VN")
        XCTAssertEqual(counted.to.code, "SGN")
    }

    func testAirDeltaComparesRecordedFlightsOfBothYears() throws {
        let lastYear = flight(start: Fixture.date(2025, 3, 14, 4, 0), hours: 3, meters: 2_000_000, from: saigon, to: taoyuan)
        let thisYear = flight(start: Fixture.date(2026, 3, 14, 4, 0), hours: 3, meters: 3_000_000, from: saigon, to: taoyuan)

        XCTAssertEqual(try XCTUnwrap(stats([lastYear, thisYear]).air.deltaFraction), 0.5, accuracy: 0.0001)
        XCTAssertEqual(stats([lastYear, thisYear]).air.flights.count, 1)
        // With a ledger in play the two years are not measured alike.
        XCTAssertNil(stats([lastYear, thisYear], ledger: [confirmed("2026-03-14", "SGN", "TPE")]).air.deltaFraction)
    }

    func testTheTopRouteIsTheMostFlownPairEitherWay() throws {
        let ledger = [
            confirmed("2026-02-01", "SGN", "DLI"),
            confirmed("2026-02-05", "DLI", "SGN"),
            confirmed("2026-05-02", "SGN", "TPE")
        ]
        let route = try XCTUnwrap(stats([], ledger: ledger).air.topRoute)

        XCTAssertEqual(route.count, 2)
        XCTAssertEqual(Set([route.from.code, route.to.code]), ["SGN", "DLI"])
    }

    // MARK: Ledger files

    private let wrappedLedger = """
    {
      "year": 2026,
      "flights": [
        {"date": "2026-03-14", "flight": "XX 101", "airline": "Example Air", "from": "sgn", "to": "TPE",
         "depart_local": "2026-03-14T11:05", "arrive_local": "2026-03-14T15:30", "status": "flown"},
        {"date": "2026-04-02", "from": "TPE", "to": "SFO", "status": "cancelled"},
        {"date": "2025-12-30", "from": "SFO", "to": "TPE"},
        {"note": "not a flight"}
      ]
    }
    """

    private let bareLedger = """
    [
      {"date": "2026-03-14", "flight": "XX 101", "from": "SGN", "to": "TPE", "status": "flown"},
      {"date": "2026-12-20", "from": "TPE", "to": "SFO", "status": "booked_future"}
    ]
    """

    func testALedgerFileDecodesInBothShapes() throws {
        let wrapped = try ConfirmedFlightStore.decodeLedger(Data(wrappedLedger.utf8))
        XCTAssertEqual(wrapped.keys.sorted(), [2025, 2026])
        XCTAssertEqual(wrapped[2026]?.count, 1)
        let first = try XCTUnwrap(wrapped[2026]?.first)
        XCTAssertEqual(first.from, "SGN")
        XCTAssertEqual(first.flight, "XX 101")
        XCTAssertEqual(first.departLocal, "2026-03-14T11:05")
        XCTAssertEqual(wrapped[2025]?.first?.to, "TPE")

        let bare = try ConfirmedFlightStore.decodeLedger(Data(bareLedger.utf8))
        XCTAssertEqual(bare[2026]?.map(\.to), ["TPE", "SFO"])

        XCTAssertThrowsError(try ConfirmedFlightStore.decodeLedger(Data("{\"hello\": 1}".utf8)))
    }

    func testImportingALedgerReplacesTheYearsItHolds() throws {
        let directory = Fixture.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("travel-ledger.json")

        try Data(wrappedLedger.utf8).write(to: file)
        XCTAssertEqual(try ConfirmedFlightStore.importLedger(at: file, directory: directory), [2025: 1, 2026: 1])
        XCTAssertEqual(ConfirmedFlightStore.flights(year: 2026, directory: directory).map(\.to), ["TPE"])
        XCTAssertEqual(ConfirmedFlightStore.flights(year: 2025, directory: directory).count, 1)

        // A second file replaces 2026 and leaves 2025 alone.
        try Data(bareLedger.utf8).write(to: file)
        XCTAssertEqual(try ConfirmedFlightStore.importLedger(at: file, directory: directory), [2026: 2])
        XCTAssertEqual(ConfirmedFlightStore.flights(year: 2026, directory: directory).map(\.to), ["TPE", "SFO"])
        XCTAssertEqual(ConfirmedFlightStore.flights(year: 2025, directory: directory).count, 1)

        ConfirmedFlightStore.remove(year: 2026, directory: directory)
        XCTAssertTrue(ConfirmedFlightStore.flights(year: 2026, directory: directory).isEmpty)
        XCTAssertTrue(ConfirmedFlightStore.flights(year: 2024, directory: directory).isEmpty)
    }

    // MARK: Airports

    func testTheAirportTableReadsItsRows() throws {
        let index = AirportIndex(tsv: """
        SGN\tTan Son Nhat International Airport\tHo Chi Minh City\tVN\t10.8188\t106.6520\t1
        DLI\tLien Khuong Airport\tDa Lat\tVN\t11.7506\t108.3670\t2
        broken row
        """)

        XCTAssertEqual(index.count, 2)
        let airport = try XCTUnwrap(index.airport(code: " sgn "))
        XCTAssertEqual(airport.city, "Ho Chi Minh City")
        XCTAssertEqual(airport.countryCode, "VN")
        XCTAssertEqual(airport.latitude, 10.8188, accuracy: 0.0001)
        XCTAssertEqual(index.airport(code: "DLI")?.sizeClass, 2)
        XCTAssertNil(index.airport(code: "ZZZ"))
    }

    func testTheNearestAirportIsWithinReach() {
        let nearSaigon = CLLocationCoordinate2D(latitude: saigon.latitude, longitude: saigon.longitude)
        XCTAssertEqual(airports.nearest(to: nearSaigon, within: 80_000)?.code, "SGN")

        let hanoi = CLLocationCoordinate2D(latitude: 21.03, longitude: 105.85)
        XCTAssertNil(airports.nearest(to: hanoi, within: 80_000))
    }

    func testTheBundledAirportTableKnowsTheMainAirports() throws {
        let bundled = try XCTUnwrap(AirportIndex.bundled, "Airports.tsv is not in the app bundle")
        XCTAssertGreaterThan(bundled.count, 3_000)
        for code in ["SFO", "SGN", "HAN", "DAD", "BKK", "TPE", "GUA", "SAL", "LHR", "NRT"] {
            XCTAssertNotNil(bundled.airport(code: code), code)
        }
    }

    // MARK: The city an airport serves

    func testAnAirportIsNamedAfterTheCityItServes() throws {
        let index = try XCTUnwrap(AirportIndex.bundled)
        let served = [
            "NRT": "Tokyo", "HND": "Tokyo", "ATH": "Athens", "ZAG": "Zagreb", "MXP": "Milan", "LIN": "Milan", "OTP": "Bucharest",
            "LJU": "Ljubljana", "TPE": "Taipei", "UIH": "Quy Nhon", "BRU": "Brussels", "IAD": "Washington", "KUL": "Kuala Lumpur",
            "NCE": "Nice", "RDU": "Raleigh", "STN": "London", "KUO": "Kuopio", "HNL": "Honolulu",
            // Cities of their own, however near a bigger one.
            "OAK": "Oakland", "SJC": "San Jose", "EWR": "Newark", "BUR": "Burbank", "LGB": "Long Beach", "ONT": "Ontario",
            "SNA": "Santa Ana", "BGY": "Bergamo", "CRL": "Charleroi", "UKB": "Kobe", "PVD": "Providence",
        ]
        for (code, city) in served {
            XCTAssertEqual(index.airport(code: code)?.displayName, city, code)
        }
    }

    /// Every row of the hand-kept table names a real airport, once, and is used.
    func testTheTableOfCitiesServedMatchesTheAirports() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "AirportCities", withExtension: "tsv"))
        let index = try XCTUnwrap(AirportIndex.bundled)
        let rows = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("#") }
        XCTAssertGreaterThan(rows.count, 200)
        var seen: Set<String> = []
        for row in rows {
            let fields = row.split(separator: "\t").map(String.init)
            XCTAssertEqual(fields.count, 2, "\(row)")
            guard fields.count == 2 else { continue }
            XCTAssertTrue(seen.insert(fields[0]).inserted, "\(fields[0]) is listed twice")
            XCTAssertEqual(index.airport(code: fields[0])?.displayName, fields[1])
        }
    }

    /// A better name for a city must not lose what the person already answered about a flight.
    func testAFlightKeepsItsIdentityWhenItsCityIsRenamed() throws {
        let table = """
        SGN\tTan Son Nhat International Airport\tHo Chi Minh City\tVN\t10.8188\t106.6520\t1
        TPE\tTaiwan Taoyuan International Airport\tTaoyuan\tTW\t25.0777\t121.2330\t1
        """
        let recorded = flight(start: Fixture.date(2026, 3, 14, 4, 10), hours: 3.25, meters: 2_300_000, from: saigon, to: taoyuan)
        let entries = [confirmed("2026-03-14", "SGN", "TPE"), confirmed("2026-05-02", "TPE", "SGN")]
        func built(_ index: AirportIndex) -> [YearReviewStats.Flight] {
            YearReviewStatsBuilder.build(
                source: Fixture.source(parts: [recorded]), flights: entries, answers: YearReviewAnswers(year: 2026),
                now: Fixture.afterTheYear, airports: index).air.flights
        }
        let before = built(AirportIndex(tsv: table))
        let after = built(AirportIndex(tsv: table, cities: "# code, city\nTPE\tTaipei\n"))
        XCTAssertEqual(before.map(\.to.name), ["Taoyuan", "Ho Chi Minh City"])
        XCTAssertEqual(after.map(\.to.name), ["Taipei", "Ho Chi Minh City"])
        XCTAssertEqual(before.map(\.id), after.map(\.id))
        XCTAssertEqual(before.map(\.to.code), after.map(\.to.code))
        XCTAssertEqual(before.map(\.meters), after.map(\.meters))
    }
}
