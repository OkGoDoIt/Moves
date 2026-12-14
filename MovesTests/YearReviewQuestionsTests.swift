import XCTest
@testable import Moves

/// Which questions are asked, and in what order. All trips here are invented.
final class YearReviewQuestionsTests: XCTestCase {
    private typealias Fixture = YearReviewFixture

    private func questions(
        _ source: YearReviewSource,
        answers: YearReviewAnswers = YearReviewAnswers(year: 2026)
    ) -> [YearReviewQuestion] {
        YearReviewQuestionBuilder.build(
            source: source,
            flights: [],
            answers: answers,
            now: Fixture.afterTheYear,
            airports: nil
        )
    }

    /// A year with more to ask than there is room for.
    ///
    /// Ground travel is 405.5 km over 15.25 hours:
    /// - Thailand, fast: 120 km in 2 h, the largest share of distance (0.296)
    /// - Vietnam, mid: 80 km in 4 h, the largest share of time (0.262)
    /// - drift: 0.5 km in 3 h (0.197 of the time)
    /// - Guatemala, mid: 36 km in 2 h (0.131)
    /// - El Salvador, mid: 18 km in 1 h (0.066)
    /// - Vietnam, slow: 1 km in a quarter of an hour (0.016, under the floor)
    /// - 150 km of identified driving in 3 h
    private func busySource() -> YearReviewSource {
        var parts: [YearReviewSource.Part] = []
        for day in 1...4 {
            parts.append(Fixture.part(
                .unknown, start: Fixture.date(2026, 2, day, 9), hours: 1, meters: 20_000, country: "VN",
                from: "Guesthouse \(day)", to: "Waterfall \(day)"
            ))
        }
        for day in 1...2 {
            parts.append(Fixture.part(.unknown, start: Fixture.date(2026, 4, day, 9), hours: 1, meters: 60_000, country: "TH"))
            parts.append(Fixture.part(.unknown, start: Fixture.date(2026, 5, day, 9), hours: 1, meters: 18_000, country: "GT"))
        }
        parts.append(Fixture.part(.unknown, start: Fixture.date(2026, 5, 9, 9), hours: 1, meters: 18_000, country: "SV"))
        parts.append(Fixture.part(.unknown, start: Fixture.date(2026, 2, 9, 9), hours: 0.25, meters: 1_000, country: "VN"))
        parts.append(Fixture.part(.unknown, start: Fixture.date(2026, 6, 1, 12), hours: 3, meters: 500, country: "VN"))
        for day in 1...3 {
            parts.append(Fixture.part(.automotive, start: Fixture.date(2026, 7, day, 9), hours: 1, meters: 50_000, country: "VN"))
        }
        parts.append(Fixture.part(.plane, start: Fixture.date(2026, 3, 14, 4), hours: 3, meters: 2_200_000, country: nil))
        return Fixture.source(
            parts: parts,
            stays: [Fixture.stay("Da Lat", country: "VN", arrival: Fixture.date(2026, 2, 1, 12), hours: 48)]
        )
    }

    func testTheLargestQuestionsAreAskedFirstAndOnlyFive() {
        let asked = questions(busySource())

        XCTAssertEqual(asked.map(\.id), [
            "flights-2026",
            "group-2026-TH-fast",
            "group-2026-VN-mid",
            "drift-2026",
            "cities-2026"
        ])
        XCTAssertEqual(asked.count, YearReviewRules.maximumQuestions)
        XCTAssertEqual(asked.map(\.impact), asked.map(\.impact).sorted(by: >))
        XCTAssertTrue(asked.allSatisfy { $0.impact >= YearReviewRules.minimumQuestionImpact })
        XCTAssertEqual(asked[1].impact, 120.0 / 405.5, accuracy: 0.0001)
        XCTAssertEqual(asked[2].impact, 4.0 / 15.25, accuracy: 0.0001)
        XCTAssertEqual(asked[3].impact, 3.0 / 15.25, accuracy: 0.0001)
        XCTAssertEqual(asked[4].impact, 0.05, accuracy: 0.0001)
    }

    func testAnsweredQuestionsAreNotAskedAgainAndTheNextOnesMoveUp() {
        var answers = YearReviewAnswers(year: 2026)
        // As the flow stores an answer: the answer itself, and the question marked answered.
        answers.answeredQuestionIDs = ["flights-2026", "cities-2026", "group-2026-TH-fast", "drift-2026"]
        answers.tripGroups["group-2026-TH-fast"] = .mode(YearReviewQuestionBuilder.bus)
        answers.leavesOutDrift = true
        let asked = questions(busySource(), answers: answers)

        // Thailand's trips now count as ground travel by bus and the drift is gone from
        // what is asked, so the smaller groups get their turn.
        XCTAssertEqual(asked.map(\.id), ["group-2026-VN-mid", "group-2026-GT-mid", "group-2026-SV-mid"])
    }

    /// "Ask me again" clears what was seen and keeps the answers: every question returns.
    func testAskingAgainBringsBackQuestionsThatHaveAnAnswer() {
        var answers = YearReviewAnswers(year: 2026)
        answers.tripGroups["group-2026-TH-fast"] = .mode(YearReviewQuestionBuilder.bus)
        answers.tripGroups["group-2026-VN-mid"] = .notTrips
        answers.leavesOutDrift = true
        for part in busySource().parts where part.isFlight {
            answers.flights[YearReviewFlights.candidateID(for: part)] = false
        }
        answers.answeredQuestionIDs = []

        XCTAssertEqual(questions(busySource(), answers: answers).map(\.id), questions(busySource()).map(\.id))
    }

    func testAQuestionMarkedAnsweredIsLeftOutEvenWithoutAnAnswer() {
        var answers = YearReviewAnswers(year: 2026)
        answers.answeredQuestionIDs = ["group-2026-VN-mid", "drift-2026"]
        let asked = questions(busySource(), answers: answers)

        XCTAssertFalse(asked.contains { $0.id == "group-2026-VN-mid" || $0.id == "drift-2026" })
        XCTAssertEqual(asked.count, 5)
        XCTAssertTrue(asked.contains { $0.id == "group-2026-SV-mid" })
    }

    func testSmallGroupsUnderTheFloorAreNeverAsked() {
        let asked = questions(busySource(), answers: {
            var answers = YearReviewAnswers(year: 2026)
            answers.answeredQuestionIDs = [
                "flights-2026", "cities-2026", "drift-2026",
                "group-2026-TH-fast", "group-2026-VN-mid", "group-2026-GT-mid", "group-2026-SV-mid"
            ]
            return answers
        }())

        XCTAssertTrue(asked.isEmpty)
    }

    func testATripGroupDescribesItsTrips() throws {
        let asked = questions(busySource())
        let question = try XCTUnwrap(asked.first { $0.id == "group-2026-VN-mid" })
        guard case .tripGroup(let group) = question.kind else {
            return XCTFail("Expected a trip group")
        }

        XCTAssertEqual(group.id, "group-2026-VN-mid")
        XCTAssertEqual(group.countryCode, "VN")
        XCTAssertFalse(group.placeName.isEmpty)
        XCTAssertEqual(group.tripCount, 4)
        XCTAssertEqual(group.meters, 80_000, accuracy: 0.1)
        XCTAssertEqual(group.seconds, 4 * 3_600, accuracy: 0.1)
        XCTAssertEqual(group.typicalSpeed, 20_000.0 / 3_600, accuracy: 0.001)
        XCTAssertEqual(group.examples.count, 3)
        XCTAssertEqual(Set(group.examples.map(\.id)).count, 3)
        XCTAssertEqual(group.examples.first?.fromName, "Guesthouse 1")
        XCTAssertEqual(group.examples.first?.toName, "Waterfall 1")
        XCTAssertEqual(group.options.map(\.id), ["motorbike", "automotive", "cycling", "bus", "boat"])
        XCTAssertEqual(group.options.first?.symbol, "scooter")
    }

    func testOptionsFollowTheSpeedBand() {
        XCTAssertEqual(YearReviewSpeedBand(speed: 1.2), .slow)
        XCTAssertEqual(YearReviewSpeedBand(speed: 2.5), .mid)
        XCTAssertEqual(YearReviewSpeedBand(speed: 11.9), .mid)
        XCTAssertEqual(YearReviewSpeedBand(speed: 12), .fast)
        XCTAssertEqual(YearReviewQuestionBuilder.options(for: .slow).map(\.id), ["walking", "running", "boat"])
        XCTAssertEqual(YearReviewQuestionBuilder.options(for: .fast).map(\.id), ["automotive", "bus", "train", "motorbike"])
        XCTAssertEqual(YearReviewQuestionBuilder.options(for: .fast)[1].symbol, "bus.fill")
        XCTAssertEqual(YearReviewQuestionBuilder.options(for: .slow).first?.symbol, TransportMode.walking.symbolName)
    }

    func testTheDriftQuestionCountsLongSlowTrips() throws {
        let asked = questions(busySource())
        let question = try XCTUnwrap(asked.first { $0.id == "drift-2026" })
        guard case .drift(let drift) = question.kind else {
            return XCTFail("Expected the drift question")
        }

        XCTAssertEqual(drift.tripCount, 1)
        XCTAssertEqual(drift.meters, 500, accuracy: 0.1)
        XCTAssertEqual(drift.seconds, 3 * 3_600, accuracy: 0.1)
        XCTAssertEqual(drift.examples.count, 1)
    }

    func testTheCityQuestionListsTheTopQualifyingCitiesWithThePersonsNames() throws {
        var stays: [YearReviewSource.Stay] = []
        let towns = ["Da Lat", "Hue", "Hoi An", "Da Nang", "Can Tho"]
        for (index, town) in towns.enumerated() {
            stays.append(Fixture.stay(
                town, country: "VN", arrival: Fixture.date(2026, index + 1, 1, 12), hours: Double(60 - index * 10)
            ))
        }
        // Too short a stay to be a city of the year.
        stays.append(Fixture.stay("Taoyuan", country: "TW", arrival: Fixture.date(2026, 8, 1, 2), hours: 3))
        var answers = YearReviewAnswers(year: 2026)
        answers.cityNames["VN|hue"] = "Huế"
        let asked = questions(Fixture.source(stays: stays), answers: answers)

        XCTAssertEqual(asked.map(\.id), ["cities-2026"])
        guard case .cityNames(let names) = try XCTUnwrap(asked.first).kind else {
            return XCTFail("Expected the city names question")
        }
        XCTAssertEqual(names.map(\.id), ["VN|da lat", "VN|hue", "VN|hoi an", "VN|da nang"])
        XCTAssertEqual(names.map(\.currentName), ["Da Lat", "Huế", "Hoi An", "Da Nang"])
        XCTAssertEqual(names.first?.hours ?? 0, 60, accuracy: 0.001)
        XCTAssertEqual(names.first?.countryCode, "VN")
    }

    func testConfirmedAndIdentifiedTripsAreNotAskedAbout() {
        var confirmed = Fixture.part(.unknown, start: Fixture.date(2026, 2, 1, 9), hours: 1, meters: 20_000)
        confirmed.reviewStateRaw = ReviewState.confirmed.rawValue
        var manual = Fixture.part(.unknown, start: Fixture.date(2026, 2, 2, 9), hours: 1, meters: 20_000)
        manual.originRaw = TimelineItemOrigin.manual.rawValue
        let drive = Fixture.part(.automotive, start: Fixture.date(2026, 2, 3, 9), hours: 1, meters: 20_000)

        XCTAssertTrue(questions(Fixture.source(parts: [confirmed, manual, drive])).isEmpty)
    }

    func testTripsWithNoCountryAreGroupedAsElsewhere() throws {
        let source = Fixture.source(parts: [
            Fixture.part(.unknown, start: Fixture.date(2026, 2, 1, 9), hours: 1, meters: 20_000, country: nil),
            Fixture.part(.stationary, start: Fixture.date(2026, 2, 2, 9), hours: 1, meters: 22_000, country: nil)
        ])
        let question = try XCTUnwrap(questions(source).first)
        guard case .tripGroup(let group) = question.kind else {
            return XCTFail("Expected a trip group")
        }

        XCTAssertEqual(question.id, "group-2026-elsewhere-mid")
        XCTAssertNil(group.countryCode)
        XCTAssertFalse(group.placeName.isEmpty)
        XCTAssertEqual(group.tripCount, 2)
        XCTAssertEqual(question.impact, 1, accuracy: 0.0001)
    }

    func testTheStatsCountOpenAndAnsweredQuestions() {
        var answers = YearReviewAnswers(year: 2026)
        answers.answeredQuestionIDs = ["flights-2026"]
        let source = busySource()
        let stats = YearReviewStatsBuilder.build(
            source: source, flights: [], answers: answers, now: Fixture.afterTheYear, airports: nil
        )

        XCTAssertEqual(stats.confidence.questionsAnswered, 1)
        XCTAssertEqual(stats.confidence.questionsOpen, questions(source, answers: answers).count)
        XCTAssertEqual(stats.confidence.uncheckedFlightCount, 1)
    }

    func testTheEngineAsksTheSameQuestions() {
        // The facade reads the bundled airports; with no flight in the year that changes nothing.
        var source = busySource()
        source.parts.removeAll { $0.isFlight }
        let answers = YearReviewAnswers(year: 2026)

        XCTAssertEqual(
            YearReviewEngine.questions(for: source, flights: [], answers: answers).map(\.id),
            questions(source, answers: answers).map(\.id)
        )
        XCTAssertEqual(
            YearReviewEngine.stats(for: source, flights: [], answers: answers, now: Fixture.afterTheYear).groundMeters,
            405_500,
            accuracy: 0.1
        )
    }
}
