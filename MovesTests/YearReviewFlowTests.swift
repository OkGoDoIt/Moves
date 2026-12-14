import XCTest
@testable import Moves

/// The year in review's flow, without the store: its wording, how answers change
/// `YearReviewAnswers`, what an import of confirmations amounted to, and its links.
final class YearReviewFlowTests: XCTestCase {
    // MARK: Wording

    func testEveryFlowKeyHasWordingInTheBundle() {
        let missing = YearReviewFlowKey.allKeys.filter { !YearReviewCopy.has($0) }
        XCTAssertEqual(missing, [], "Keys without text in YearReviewFlowCopy.json")
    }

    func testFlowKeysAreUniqueAndPrefixed() {
        XCTAssertEqual(Set(YearReviewFlowKey.allKeys).count, YearReviewFlowKey.allKeys.count)
        XCTAssertEqual(YearReviewFlowKey.allKeys.filter { !$0.hasPrefix("flow.") }, [])
    }

    func testFlowCopyFileHasNoKeyTheFlowDoesNotUse() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "YearReviewFlowCopy", withExtension: "json"))
        let entries = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        let unused = Set(entries.keys).subtracting(YearReviewFlowKey.allKeys)
        XCTAssertEqual(unused.sorted(), [])
    }

    func testFlowWordingAvoidsJargon() {
        let jargon = ["inferred", "classifier", "ledger", "heuristic"]
        for key in YearReviewFlowKey.allCases {
            let text = key.text().lowercased()
            for word in jargon {
                XCTAssertFalse(text.contains(word), "\(key.rawValue) says \"\(word)\"")
            }
        }
    }

    func testCountedPicksOneOrSeveralAndFillsTheCount() {
        let one = YearReviewFlowKey.counted(1, one: .flightsCountOne, other: .flightsCountOther)
        let several = YearReviewFlowKey.counted(12, one: .flightsCountOne, other: .flightsCountOther)
        XCTAssertEqual(one, YearReviewFlowKey.flightsCountOne.text())
        XCTAssertEqual(several, YearReviewFlowKey.flightsCountOther.text(["count": "12"]))
        XCTAssertFalse(several.contains("{count}"))
    }

    func testPlaceholdersTheViewsFillAreInTheWording() {
        let expected: [(YearReviewFlowKey, [String])] = [
            (.title, ["year"]),
            (.progress, ["index", "count"]),
            (.emptyTitle, ["year"]),
            (.introTitle, ["year"]),
            (.introQuestionsOther, ["count"]),
            (.flightsCountOther, ["count"]),
            (.flightsImportedOne, ["year"]),
            (.flightsImportedOther, ["count", "year"]),
            (.flightsImportedOtherYears, ["year"]),
            (.flightsFailed, ["reason"]),
            (.flightsRemoveTitle, ["year"]),
            (.route, ["from", "to"]),
            (.exampleDetail, ["distance", "time"]),
            (.questionFlightsToggle, ["route"]),
            (.questionFlightsSummaryOne, ["distance"]),
            (.questionFlightsSummaryOther, ["count", "distance"]),
            (.questionTripGroupTitleOne, ["place"]),
            (.questionTripGroupTitleOther, ["count", "place"]),
            (.questionTripGroupBody, ["distance", "time", "speed"]),
            (.questionTripGroupBodyNoSpeed, ["distance", "time"]),
            (.questionDriftTitleOther, ["count"]),
            (.questionDriftBody, ["distance", "time"]),
            (.questionCityNamesField, ["name"]),
            (.factsCitiesFooter, ["hours"]),
            (.factsCitiesNone, ["hours"]),
            (.factsCityHideLabel, ["name"]),
            (.factsCityShowLabel, ["name"]),
            (.factsAirConfirmed, ["distance"]),
            (.factsAirEstimated, ["distance"]),
        ]
        for (key, names) in expected {
            let text = key.text()
            for name in names {
                XCTAssertTrue(text.contains("{\(name)}"), "\(key.rawValue) has no {\(name)}")
            }
            let filled = key.text(Dictionary(uniqueKeysWithValues: names.map { ($0, "x") }))
            XCTAssertFalse(filled.contains("{"), "\(key.rawValue) has a placeholder no view fills: \(filled)")
        }
    }

    // MARK: Answers

    func testSetFlightStoresTheChoice() {
        var answers = YearReviewAnswers(year: 2026)
        answers.setFlight("a", counted: false)
        answers.setFlight("b", counted: true)
        answers.setFlight("a", counted: true)
        XCTAssertEqual(answers.flights, ["a": true, "b": true])
    }

    func testSetFlightsKeepsEarlierChoicesForOtherFlights() {
        var answers = YearReviewAnswers(year: 2026)
        answers.setFlight("earlier", counted: false)
        answers.setFlights(["a": true, "b": false])
        XCTAssertEqual(answers.flights, ["earlier": false, "a": true, "b": false])
    }

    func testFlightCandidateUsesTheAnswerBeforeTheDefault() {
        let candidate = YearReviewQuestion.FlightCandidate(
            id: "c1", flight: Self.flight(id: "c1"), countedByDefault: true, note: nil
        )
        var answers = YearReviewAnswers(year: 2026)
        XCTAssertTrue(candidate.isCounted(in: answers))
        answers.setFlight("c1", counted: false)
        XCTAssertFalse(candidate.isCounted(in: answers))
    }

    func testAnswerTripGroupReplacesTheEarlierAnswer() {
        var answers = YearReviewAnswers(year: 2026)
        let motorbike = YearReviewQuestion.ModeOption(id: "motorbike", label: "Motorbike", symbol: "scooter")
        answers.answerTripGroup(id: "VN-slow", .unsure)
        answers.answerTripGroup(id: "VN-slow", .mode(motorbike))
        answers.answerTripGroup(id: "US-fast", .notTrips)
        XCTAssertEqual(answers.tripGroups, ["VN-slow": .mode(motorbike), "US-fast": .notTrips])
    }

    func testAnswerDrift() {
        var answers = YearReviewAnswers(year: 2026)
        XCTAssertNil(answers.leavesOutDrift)
        answers.answerDrift(leaveOut: true)
        XCTAssertEqual(answers.leavesOutDrift, true)
        answers.answerDrift(leaveOut: false)
        XCTAssertEqual(answers.leavesOutDrift, false)
    }

    func testRenameStoresOnlyANameThatChanged() {
        var answers = YearReviewAnswers(year: 2026)
        XCTAssertFalse(answers.rename(cityID: "hcmc", to: "Ho Chi Minh City", currentName: "Ho Chi Minh City"))
        XCTAssertFalse(answers.rename(cityID: "hcmc", to: "  Ho Chi Minh City ", currentName: "Ho Chi Minh City"))
        XCTAssertFalse(answers.rename(cityID: "hcmc", to: "", currentName: "Ho Chi Minh City"))
        XCTAssertFalse(answers.rename(cityID: "hcmc", to: "   \n", currentName: "Ho Chi Minh City"))
        XCTAssertEqual(answers.cityNames, [:])

        XCTAssertTrue(answers.rename(cityID: "hcmc", to: " Saigon ", currentName: "Ho Chi Minh City"))
        XCTAssertEqual(answers.cityNames, ["hcmc": "Saigon"])
    }

    func testBlankRenameLeavesAnEarlierNameAlone() {
        var answers = YearReviewAnswers(year: 2026)
        answers.rename(cityID: "hcmc", to: "Saigon", currentName: "Ho Chi Minh City")
        XCTAssertFalse(answers.rename(cityID: "hcmc", to: "", currentName: "Saigon"))
        XCTAssertEqual(answers.cityNames, ["hcmc": "Saigon"])
    }

    func testHidingAndRestoringACity() {
        var answers = YearReviewAnswers(year: 2026)
        answers.setCity("oakland", hidden: true)
        answers.setCity("oakland", hidden: true)
        answers.setCity("daly-city", hidden: true)
        XCTAssertEqual(answers.hiddenCityIDs, ["oakland", "daly-city"])
        answers.setCity("oakland", hidden: false)
        answers.setCity("never-hidden", hidden: false)
        XCTAssertEqual(answers.hiddenCityIDs, ["daly-city"])
    }

    func testAskAgainClearsWhatWasSeenAndKeepsTheAnswers() {
        var answers = YearReviewAnswers(year: 2026)
        answers.setFlight("a", counted: false)
        answers.answerDrift(leaveOut: true)
        answers.setCity("oakland", hidden: true)
        answers.markAnswered("flights")
        answers.markAnswered(["drift", "names", "flights"])
        XCTAssertEqual(answers.answeredQuestionIDs, ["flights", "drift", "names"])

        answers.askAgain()
        XCTAssertEqual(answers.answeredQuestionIDs, [])
        XCTAssertEqual(answers.flights, ["a": false])
        XCTAssertEqual(answers.leavesOutDrift, true)
        XCTAssertEqual(answers.hiddenCityIDs, ["oakland"])
    }

    func testAnswersSurviveCoding() throws {
        var answers = YearReviewAnswers(year: 2026)
        answers.setFlight("a", counted: false)
        answers.answerTripGroup(
            id: "g", .mode(YearReviewQuestion.ModeOption(id: "bus", label: "Bus", symbol: "bus"))
        )
        answers.rename(cityID: "hcmc", to: "Saigon", currentName: "Ho Chi Minh City")
        answers.markAnswered("g")
        let decoded = try JSONDecoder().decode(YearReviewAnswers.self, from: JSONEncoder().encode(answers))
        XCTAssertEqual(decoded, answers)
    }

    // MARK: Confirmed flights

    func testImportOutcome() {
        XCTAssertEqual(YearReviewFlightImportOutcome.make(stored: [2026: 14, 2025: 3], year: 2026), .added(14))
        XCTAssertEqual(YearReviewFlightImportOutcome.make(stored: [2025: 3], year: 2026), .otherYearsOnly)
        XCTAssertEqual(YearReviewFlightImportOutcome.make(stored: [2026: 0, 2025: 3], year: 2026), .otherYearsOnly)
        XCTAssertEqual(YearReviewFlightImportOutcome.make(stored: [:], year: 2026), .nothingFound)
        XCTAssertEqual(YearReviewFlightImportOutcome.make(stored: [2026: 0], year: 2026), .nothingFound)
    }

    func testImportMessagesNameTheYearWithoutGrouping() {
        let added = YearReviewFlightImportOutcome.added(2).message(year: 2026)
        XCTAssertTrue(added.contains("2026"))
        XCTAssertTrue(added.contains("2"))
        XCTAssertFalse(added.contains("{"))
        XCTAssertFalse(YearReviewFlightImportOutcome.otherYearsOnly.message(year: 2026).contains("{"))
        XCTAssertEqual(
            YearReviewFlightImportOutcome.nothingFound.message(year: 2026),
            YearReviewFlowKey.flightsImportedNone.text()
        )
    }

    // MARK: Links

    func testDeepLinkYear() throws {
        XCTAssertEqual(YearReviewDeepLink.year(from: try XCTUnwrap(URL(string: "moves://year-review"))), 0)
        XCTAssertEqual(YearReviewDeepLink.year(from: try XCTUnwrap(URL(string: "moves://year-review/"))), 0)
        XCTAssertEqual(YearReviewDeepLink.year(from: try XCTUnwrap(URL(string: "moves://year-review/2025"))), 2025)
        XCTAssertEqual(YearReviewDeepLink.year(from: try XCTUnwrap(URL(string: "moves://year-review/2025/extra"))), 2025)
        XCTAssertEqual(YearReviewDeepLink.year(from: try XCTUnwrap(URL(string: "moves://year-review/latest"))), 0)
        XCTAssertEqual(YearReviewDeepLink.year(from: try XCTUnwrap(URL(string: "moves://year-review/12"))), 0)
    }

    func testResolvedYearPrefersTheRequestThenTheSelectionThenNow() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 12)))
        XCTAssertEqual(YearReviewDeepLink.resolvedYear(requested: 2024, selected: 2025, now: now, calendar: calendar), 2024)
        XCTAssertEqual(YearReviewDeepLink.resolvedYear(requested: 0, selected: 2025, now: now, calendar: calendar), 2025)
        XCTAssertEqual(YearReviewDeepLink.resolvedYear(requested: 0, selected: nil, now: now, calendar: calendar), 2026)
    }

    // MARK: Small pieces

    func testFactsConfirmedMemoIsPerYear() throws {
        let suite = "YearReviewFlowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertFalse(YearReviewFlowMemo.factsConfirmed(year: 2026, defaults: defaults))
        YearReviewFlowMemo.setFactsConfirmed(true, year: 2026, defaults: defaults)
        XCTAssertTrue(YearReviewFlowMemo.factsConfirmed(year: 2026, defaults: defaults))
        XCTAssertFalse(YearReviewFlowMemo.factsConfirmed(year: 2025, defaults: defaults))
        YearReviewFlowMemo.setFactsConfirmed(false, year: 2026, defaults: defaults)
        XCTAssertFalse(YearReviewFlowMemo.factsConfirmed(year: 2026, defaults: defaults))
    }

    func testAYearWithNothingHasNothingToShow() {
        var stats = Self.emptyStats()
        XCTAssertTrue(stats.hasNothingToShow)

        stats.air.flights = [Self.flight(id: "only")]
        XCTAssertFalse(stats.hasNothingToShow, "A year known only from confirmations still has a story")

        stats = Self.emptyStats()
        stats.activeDays = 1
        stats.groundMeters = 800
        XCTAssertFalse(stats.hasNothingToShow)
    }

    func testEndpointShowsTheCodeWhenThereIsOne() {
        let coded = YearReviewStats.Endpoint(code: "SFO", name: "San Francisco", latitude: 37.62, longitude: -122.38, countryCode: "US")
        let named = YearReviewStats.Endpoint(code: nil, name: "Hong Kong", latitude: 22.31, longitude: 113.91, countryCode: "HK")
        let blank = YearReviewStats.Endpoint(code: "", name: "Da Nang", latitude: 16.04, longitude: 108.2, countryCode: "VN")
        XCTAssertEqual(YearReviewFlowFormat.endpoint(coded), "SFO")
        XCTAssertEqual(YearReviewFlowFormat.endpoint(named), "Hong Kong")
        XCTAssertEqual(YearReviewFlowFormat.endpoint(blank), "Da Nang")
        XCTAssertEqual(YearReviewFlowFormat.year(2026), "2026")
    }

    // MARK: Synthetic values

    private static func flight(id: String) -> YearReviewStats.Flight {
        YearReviewStats.Flight(
            id: id,
            departure: Date(timeIntervalSince1970: 1_773_500_000),
            arrival: nil,
            from: YearReviewStats.Endpoint(code: "SFO", name: "San Francisco", latitude: 37.62, longitude: -122.38, countryCode: "US"),
            to: YearReviewStats.Endpoint(code: "HKG", name: "Hong Kong", latitude: 22.31, longitude: 113.91, countryCode: "HK"),
            meters: 11_100_000,
            flightNumber: "XX 100",
            source: .inferred
        )
    }

    private static func emptyStats() -> YearReviewStats {
        YearReviewStats(
            year: 2026,
            builtAt: Date(timeIntervalSince1970: 1_797_000_000),
            activeDays: 0,
            longestStreakDays: 0,
            groundMeters: 0,
            groundSeconds: 0,
            groundDeltaFraction: nil,
            modes: [],
            unidentifiedMeters: 0,
            unidentifiedSeconds: 0,
            air: YearReviewStats.Air(meters: 0, seconds: 0, deltaFraction: nil, flights: [], isConfirmed: false, topRoute: nil),
            steps: nil,
            countries: [],
            cities: [],
            monthlyGroundMeters: Array(repeating: 0, count: 12),
            rhythm: nil,
            confidence: YearReviewStats.Confidence(
                identifiedGroundFraction: 0,
                uncheckedFlightCount: 0,
                ledgerOnlyFlightCount: 0,
                questionsAnswered: 0,
                questionsOpen: 0
            )
        )
    }
}
