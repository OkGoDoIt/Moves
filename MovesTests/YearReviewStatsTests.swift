import CoreLocation
import XCTest
@testable import Moves

/// Hand-built inputs for the year in review tests. Everything is made up: the places are
/// real cities, the trips and stays are nobody's.
enum YearReviewFixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = 1
        return calendar
    }()

    /// After the year is over, so nothing is cut at "today".
    static let afterTheYear = date(2027, 1, 15, 12, 0)

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func source(
        parts: [YearReviewSource.Part] = [],
        stays: [YearReviewSource.Stay] = [],
        year: Int = 2026
    ) -> YearReviewSource {
        YearReviewSource(year: year, parts: parts, stays: stays, calendar: calendar)
    }

    /// A stay with a geocoded town and no coordinates, so its city id is "CC|name" in
    /// lower case whatever the bundled city list holds.
    static func stay(
        _ locality: String,
        country: String,
        arrival: Date,
        hours: Double,
        categoryRaw: String? = nil,
        photos: [YearReviewSource.Photo] = []
    ) -> YearReviewSource.Stay {
        YearReviewSource.Stay(
            dayStart: calendar.startOfDay(for: arrival),
            arrival: arrival,
            departure: arrival.addingTimeInterval(hours * 3600),
            name: locality,
            countryCode: country,
            locality: locality,
            categoryRaw: categoryRaw,
            photos: photos
        )
    }

    static func part(
        _ mode: TransportMode,
        start: Date,
        hours: Double,
        meters: Double,
        country: String? = "VN",
        from: String? = nil,
        to: String? = nil
    ) -> YearReviewSource.Part {
        YearReviewSource.Part(
            dayStart: calendar.startOfDay(for: start),
            start: start,
            end: start.addingTimeInterval(hours * 3600),
            meters: meters,
            modeRaw: mode.rawValue,
            startName: from,
            startCountryCode: country,
            endName: to
        )
    }

    static func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("YearReviewTests-\(UUID().uuidString)", isDirectory: true)
    }
}

final class YearReviewStatsTests: XCTestCase {
    private typealias Fixture = YearReviewFixture

    private func stats(
        _ source: YearReviewSource,
        answers: YearReviewAnswers = YearReviewAnswers(year: 2026),
        now: Date = YearReviewFixture.afterTheYear
    ) -> YearReviewStats {
        YearReviewStatsBuilder.build(source: source, flights: [], answers: answers, now: now, airports: nil)
    }

    // MARK: Cities and countries

    /// A country passed through is not counted, but it is kept for its passport stamp.
    func testAShortStayIsATransitNotACountry() throws {
        let source = Fixture.source(stays: [
            Fixture.stay("Da Lat", country: "VN", arrival: Fixture.date(2026, 3, 1, 8), hours: 40),
            Fixture.stay("Taoyuan", country: "TW", arrival: Fixture.date(2026, 3, 4, 2), hours: 3)
        ])
        let result = stats(source)
        XCTAssertEqual(result.countries.map(\.id), ["VN"])
        XCTAssertEqual(result.transitCountries.map(\.id), ["TW"])
        XCTAssertEqual(try XCTUnwrap(result.transitCountries.first).hours, 3, accuracy: 0.001)
        let model = YearReviewCountriesModel(stats: result)
        XCTAssertEqual(model.stamps.map(\.countryCode), ["TW"])
    }

    /// The walking chapter prefers Apple Health's count and falls back to the timeline.
    func testOnFootPrefersHealth() {
        var stats = YearReviewStats.sample
        let fromHealth = YearReviewFootModel(stats: stats, units: .kilometers)
        XCTAssertEqual(fromHealth.totalNumber, YearReviewFormat.distance(stats.health!.meters, .kilometers))
        XCTAssertNotNil(fromHealth.bestDaySteps)
        stats.health = nil
        let fromTimeline = YearReviewFootModel(stats: stats, units: .kilometers)
        XCTAssertEqual(fromTimeline.totalNumber, YearReviewFormat.distance(stats.footMonthlyMeters.reduce(0, +), .kilometers))
        XCTAssertNil(fromTimeline.bestDaySteps)
    }

    /// Time in a city is more than its stops: trips around town and a missed night count,
    /// a gap of days does not, and a trip to another city never does.
    func testTimeBetweenStopsInOneCityCountsAsBeingThere() throws {
        let source = Fixture.source(stays: [
            // Two four-hour stops in Hue, ten hours apart: 18 hours there, though the stops
            // alone come to 8 and would not count.
            Fixture.stay("Hue", country: "VN", arrival: Fixture.date(2026, 2, 1, 8), hours: 4),
            Fixture.stay("Hue", country: "VN", arrival: Fixture.date(2026, 2, 1, 22), hours: 4),
            // Then Da Lat the next morning: the night between the cities is nobody's.
            Fixture.stay("Da Lat", country: "VN", arrival: Fixture.date(2026, 2, 2, 9), hours: 5),
            // Back in Da Lat a week later: the week between is not filled.
            Fixture.stay("Da Lat", country: "VN", arrival: Fixture.date(2026, 2, 9, 9), hours: 5)
        ])
        let result = stats(source)
        let hue = try XCTUnwrap(result.cities.first { $0.id == "VN|hue" })
        let daLat = try XCTUnwrap(result.cities.first { $0.id == "VN|da lat" })
        XCTAssertEqual(hue.hours, 18, accuracy: 0.001)
        XCTAssertTrue(hue.qualifies)
        XCTAssertEqual(daLat.hours, 10, accuracy: 0.001)
        XCTAssertFalse(daLat.qualifies)
    }

    func testACityNeedsSixteenHours() throws {
        let source = Fixture.source(stays: [
            Fixture.stay("Hue", country: "VN", arrival: Fixture.date(2026, 2, 1, 8), hours: 15 + 59.0 / 60),
            Fixture.stay("Da Lat", country: "VN", arrival: Fixture.date(2026, 3, 1, 8), hours: 16),
            Fixture.stay("Hoi An", country: "VN", arrival: Fixture.date(2026, 4, 1, 8), hours: 9),
            Fixture.stay("Hoi An", country: "VN", arrival: Fixture.date(2026, 4, 9, 8), hours: 8)
        ])
        let result = stats(source)

        let hue = try XCTUnwrap(result.cities.first { $0.id == "VN|hue" })
        let daLat = try XCTUnwrap(result.cities.first { $0.id == "VN|da lat" })
        let hoiAn = try XCTUnwrap(result.cities.first { $0.id == "VN|hoi an" })
        XCTAssertFalse(hue.qualifies)
        XCTAssertTrue(daLat.qualifies)
        XCTAssertTrue(hoiAn.qualifies)
        XCTAssertEqual(hoiAn.hours, 17, accuracy: 0.001)
        XCTAssertEqual(result.qualifyingCities.map(\.id), ["VN|hoi an", "VN|da lat"])

        let vietnam = try XCTUnwrap(result.countries.first)
        XCTAssertEqual(result.countries.count, 1)
        XCTAssertEqual(vietnam.id, "VN")
        XCTAssertEqual(vietnam.cityCount, 2)
        XCTAssertEqual(vietnam.region, "Asia")
        XCTAssertGreaterThanOrEqual(vietnam.days, 4)
        XCTAssertGreaterThan(vietnam.shareOfYear, 0)
        XCTAssertLessThanOrEqual(vietnam.shareOfYear, 1)
    }

    func testAHiddenCityDoesNotQualifyAndANameFromThePersonWins() throws {
        let source = Fixture.source(stays: [
            Fixture.stay("Da Lat", country: "VN", arrival: Fixture.date(2026, 3, 1, 8), hours: 40),
            Fixture.stay("Ho Chi Minh City", country: "VN", arrival: Fixture.date(2026, 3, 5, 8), hours: 30)
        ])
        var answers = YearReviewAnswers(year: 2026)
        answers.hiddenCityIDs = ["VN|da lat"]
        answers.cityNames["VN|ho chi minh city"] = "Saigon"
        let result = stats(source, answers: answers)

        let daLat = try XCTUnwrap(result.cities.first { $0.id == "VN|da lat" })
        XCTAssertFalse(daLat.qualifies)
        XCTAssertEqual(result.qualifyingCities.map(\.name), ["Saigon"])
        XCTAssertEqual(result.countries.first?.cityCount, 1)
    }

    func testAnAirportTransitDoesNotListACountry() {
        let source = Fixture.source(stays: [
            Fixture.stay("Da Lat", country: "VN", arrival: Fixture.date(2026, 3, 1, 8), hours: 40),
            Fixture.stay("Taoyuan", country: "TW", arrival: Fixture.date(2026, 3, 4, 2), hours: 3)
        ])
        let result = stats(source)

        XCTAssertEqual(result.countries.map(\.id), ["VN"])
        XCTAssertEqual(result.cities.first { $0.countryCode == "TW" }?.qualifies, false)
    }

    func testAStayIsCutAtTheEdgesOfTheYear() throws {
        let source = Fixture.source(stays: [
            // Ten hours of it are in 2026.
            Fixture.stay("Da Lat", country: "VN", arrival: Fixture.date(2025, 12, 31, 0), hours: 34),
            Fixture.stay("Hue", country: "VN", arrival: Fixture.date(2025, 6, 1, 0), hours: 100)
        ])
        let result = stats(source)

        XCTAssertEqual(result.cities.map(\.id), ["VN|da lat"])
        XCTAssertEqual(try XCTUnwrap(result.cities.first).hours, 10, accuracy: 0.001)
        XCTAssertTrue(result.countries.isEmpty)
    }

    func testPhotosNeverComeFromHomeOrAPrivacyZone() throws {
        let taken = Fixture.date(2026, 3, 2, 10)
        let zone = PrivacyZone(
            id: UUID(), name: "Home", category: .home, latitude: 11.94, longitude: 108.44, radiusMeters: 200
        )
        var source = Fixture.source(stays: [
            Fixture.stay(
                "Da Lat", country: "VN", arrival: Fixture.date(2026, 3, 1, 8), hours: 40, categoryRaw: "home",
                photos: [YearReviewSource.Photo(assetID: "at-home", capturedAt: taken)]
            ),
            Fixture.stay(
                "Da Lat", country: "VN", arrival: Fixture.date(2026, 3, 3, 8), hours: 5,
                photos: [
                    YearReviewSource.Photo(assetID: "at-the-lake", capturedAt: taken),
                    YearReviewSource.Photo(assetID: "by-the-door", capturedAt: taken, latitude: 11.9401, longitude: 108.4401),
                    YearReviewSource.Photo(assetID: "last-year", capturedAt: Fixture.date(2025, 3, 2))
                ]
            )
        ])
        source.privacyZones = [zone]
        let result = stats(source)

        XCTAssertEqual(try XCTUnwrap(result.cities.first).photoAssetIDs, ["at-the-lake"])
    }

    // MARK: Ground travel and answers

    private func groundSource() -> YearReviewSource {
        Fixture.source(parts: [
            Fixture.part(.unknown, start: Fixture.date(2026, 3, 2, 9), hours: 1, meters: 20_000),
            Fixture.part(.unknown, start: Fixture.date(2026, 3, 3, 9), hours: 1, meters: 20_000),
            Fixture.part(.walking, start: Fixture.date(2026, 4, 3, 18), hours: 1, meters: 5_000)
        ])
    }

    func testUnidentifiedTripsStayOutOfTheModes() {
        let result = stats(groundSource())

        XCTAssertEqual(result.groundMeters, 45_000, accuracy: 0.1)
        XCTAssertEqual(result.unidentifiedMeters, 40_000, accuracy: 0.1)
        XCTAssertEqual(result.unidentifiedSeconds, 7_200, accuracy: 0.1)
        XCTAssertEqual(result.modes.map(\.id), ["walking"])
        XCTAssertEqual(result.confidence.identifiedGroundFraction, 5.0 / 45.0, accuracy: 0.0001)
        XCTAssertEqual(result.monthlyGroundMeters.count, 12)
        XCTAssertEqual(result.monthlyGroundMeters[2], 40_000, accuracy: 0.1)
        XCTAssertEqual(result.monthlyGroundMeters[3], 5_000, accuracy: 0.1)
    }

    func testATripGroupAnswerMovesDistanceIntoACustomMode() throws {
        var answers = YearReviewAnswers(year: 2026)
        let motorbike = YearReviewQuestion.ModeOption(id: "motorbike", label: "Motorbike", symbol: "scooter")
        answers.tripGroups["group-2026-VN-mid"] = .mode(motorbike)
        let result = stats(groundSource(), answers: answers)

        XCTAssertEqual(result.groundMeters, 45_000, accuracy: 0.1)
        XCTAssertEqual(result.unidentifiedMeters, 0, accuracy: 0.1)
        XCTAssertEqual(result.modes.map(\.id), ["motorbike", "walking"])
        let mode = try XCTUnwrap(result.modes.first)
        XCTAssertEqual(mode.label, "Motorbike")
        XCTAssertEqual(mode.symbol, "scooter")
        XCTAssertEqual(mode.meters, 40_000, accuracy: 0.1)
        XCTAssertEqual(mode.seconds, 7_200, accuracy: 0.1)
        XCTAssertEqual(mode.confirmedFraction, 1, accuracy: 0.0001)
        XCTAssertEqual(result.confidence.identifiedGroundFraction, 1, accuracy: 0.0001)
        XCTAssertFalse(result.modes.contains { $0.id == "unknown" || $0.id == "plane" })
    }

    func testABuiltInAnswerJoinsTheModeAlreadyThere() throws {
        var answers = YearReviewAnswers(year: 2026)
        let walking = YearReviewQuestion.ModeOption(id: "walking", label: "On foot", symbol: "figure.walk")
        answers.tripGroups["group-2026-VN-mid"] = .mode(walking)
        let result = stats(groundSource(), answers: answers)

        XCTAssertEqual(result.modes.map(\.id), ["walking"])
        let mode = try XCTUnwrap(result.modes.first)
        XCTAssertEqual(mode.meters, 45_000, accuracy: 0.1)
        XCTAssertEqual(mode.symbol, TransportMode.walking.symbolName)
        XCTAssertEqual(mode.confirmedFraction, 40.0 / 45.0, accuracy: 0.0001)
    }

    func testNotTripsRemovesAGroupAndUnsureKeepsItUnidentified() {
        var answers = YearReviewAnswers(year: 2026)
        answers.tripGroups["group-2026-VN-mid"] = .notTrips
        let removed = stats(groundSource(), answers: answers)
        XCTAssertEqual(removed.groundMeters, 5_000, accuracy: 0.1)
        XCTAssertEqual(removed.groundSeconds, 3_600, accuracy: 0.1)
        XCTAssertEqual(removed.unidentifiedMeters, 0, accuracy: 0.1)
        XCTAssertEqual(removed.monthlyGroundMeters.reduce(0, +), 5_000, accuracy: 0.1)
        // Days out are counted as Insights counts them, whatever was answered.
        XCTAssertEqual(removed.activeDays, 3)

        answers.tripGroups["group-2026-VN-mid"] = .unsure
        let unsure = stats(groundSource(), answers: answers)
        XCTAssertEqual(unsure.groundMeters, 45_000, accuracy: 0.1)
        XCTAssertEqual(unsure.unidentifiedMeters, 40_000, accuracy: 0.1)
    }

    func testDriftIsLeftOutOnlyWhenThePersonSaysSo() {
        let source = Fixture.source(parts: [
            // Three hours to cover a kilometer: the phone wandering.
            Fixture.part(.walking, start: Fixture.date(2026, 5, 1, 13), hours: 3, meters: 1_000),
            Fixture.part(.walking, start: Fixture.date(2026, 5, 2, 8), hours: 1, meters: 4_000)
        ])
        var answers = YearReviewAnswers(year: 2026)
        XCTAssertEqual(stats(source, answers: answers).groundMeters, 5_000, accuracy: 0.1)

        answers.leavesOutDrift = false
        XCTAssertEqual(stats(source, answers: answers).groundSeconds, 4 * 3_600, accuracy: 0.1)

        answers.leavesOutDrift = true
        let cleaned = stats(source, answers: answers)
        XCTAssertEqual(cleaned.groundMeters, 4_000, accuracy: 0.1)
        XCTAssertEqual(cleaned.groundSeconds, 3_600, accuracy: 0.1)
        XCTAssertEqual(cleaned.monthlyGroundMeters[4], 4_000, accuracy: 0.1)
    }

    func testAConfirmedSlowWalkIsNotDrift() {
        var walk = Fixture.part(.walking, start: Fixture.date(2026, 5, 1, 13), hours: 3, meters: 1_000)
        walk.reviewStateRaw = ReviewState.confirmed.rawValue
        var answers = YearReviewAnswers(year: 2026)
        answers.leavesOutDrift = true
        let result = stats(Fixture.source(parts: [walk]), answers: answers)

        XCTAssertEqual(result.groundMeters, 1_000, accuracy: 0.1)
        XCTAssertEqual(result.modes.first?.confirmedFraction ?? 0, 1, accuracy: 0.0001)
    }

    // MARK: Rhythm

    private func rhythmSource() -> YearReviewSource {
        var parts: [YearReviewSource.Part] = []
        // Twelve mornings on foot, eight to nine.
        for day in 5...16 {
            parts.append(Fixture.part(.walking, start: Fixture.date(2026, 1, day, 8), hours: 1, meters: 4_000))
        }
        // Twenty hours nobody could identify.
        for day in 20...23 {
            parts.append(Fixture.part(.unknown, start: Fixture.date(2026, 1, day, 12), hours: 5, meters: 99_000))
        }
        return Fixture.source(parts: parts)
    }

    func testRhythmIsNilWhenTooLittleOfTheYearIsIdentified() {
        XCTAssertNil(stats(rhythmSource()).rhythm)
    }

    func testRhythmAppearsOnceTheUnidentifiedTripsAreAnswered() throws {
        var answers = YearReviewAnswers(year: 2026)
        answers.tripGroups["group-2026-VN-mid"] = .notTrips
        let rhythm = try XCTUnwrap(stats(rhythmSource(), answers: answers).rhythm)

        XCTAssertEqual(rhythm.coverage, 1, accuracy: 0.0001)
        XCTAssertEqual(rhythm.hourShares.count, 24)
        XCTAssertEqual(rhythm.weekdayShares.count, 7)
        XCTAssertEqual(rhythm.busiestHour, 8)
        XCTAssertEqual(rhythm.hourShares[8], 1, accuracy: 0.0001)
        XCTAssertEqual(rhythm.weekdayShares.reduce(0, +), 1, accuracy: 0.0001)
        XCTAssertNotEqual(rhythm.busiestWeekday, rhythm.quietestWeekday)
    }

    func testRhythmIsNilUnderTenIdentifiedHours() {
        let source = Fixture.source(parts: [
            Fixture.part(.walking, start: Fixture.date(2026, 1, 5, 8), hours: 2, meters: 8_000)
        ])
        XCTAssertNil(stats(source).rhythm)
    }

    // MARK: Days, deltas, steps

    func testActiveDaysAndStreakFollowTheInsightsRule() {
        let source = Fixture.source(parts: [
            Fixture.part(.walking, start: Fixture.date(2026, 9, 14, 9), hours: 0.2, meters: 600),
            Fixture.part(.walking, start: Fixture.date(2026, 9, 15, 9), hours: 0.2, meters: 800),
            Fixture.part(.walking, start: Fixture.date(2026, 9, 16, 9), hours: 0.1, meters: 100),
            Fixture.part(.plane, start: Fixture.date(2026, 9, 17, 9), hours: 2, meters: 900_000)
        ])
        let result = stats(source)

        XCTAssertEqual(result.activeDays, 3)
        XCTAssertEqual(result.longestStreakDays, 2)
        // The flight is a day out, and no part of ground travel.
        XCTAssertEqual(result.groundMeters, 1_500, accuracy: 0.1)
    }

    func testGroundDeltaComparesRecordedDistanceOverTheSameDates() throws {
        let source = Fixture.source(parts: [
            Fixture.part(.walking, start: Fixture.date(2025, 6, 1, 9), hours: 2, meters: 10_000),
            Fixture.part(.walking, start: Fixture.date(2025, 9, 1, 9), hours: 2, meters: 50_000),
            Fixture.part(.walking, start: Fixture.date(2026, 6, 1, 9), hours: 2, meters: 15_000),
            Fixture.part(.unknown, start: Fixture.date(2026, 6, 2, 9), hours: 1, meters: 5_000)
        ])

        // Year over: all of 2025.
        XCTAssertEqual(try XCTUnwrap(stats(source).groundDeltaFraction), (20_000.0 - 60_000) / 60_000, accuracy: 0.0001)

        // Year in progress: 2025 only up to the same date.
        let midYear = Fixture.date(2026, 6, 30, 12)
        XCTAssertEqual(try XCTUnwrap(stats(source, now: midYear).groundDeltaFraction), 1, accuracy: 0.0001)

        // An answer changes this year's total, not the comparison.
        var answers = YearReviewAnswers(year: 2026)
        answers.tripGroups["group-2026-VN-slow"] = .notTrips
        let answered = stats(source, answers: answers, now: midYear)
        XCTAssertEqual(answered.groundMeters, 15_000, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(answered.groundDeltaFraction), 1, accuracy: 0.0001)
    }

    func testGroundDeltaIsNilWithoutAYearBefore() {
        let source = Fixture.source(parts: [
            Fixture.part(.walking, start: Fixture.date(2026, 6, 1, 9), hours: 2, meters: 15_000)
        ])
        XCTAssertNil(stats(source).groundDeltaFraction)
    }

    func testStepsSumTheTripsThatHaveACount() throws {
        var walk = Fixture.part(.walking, start: Fixture.date(2026, 3, 5, 9), hours: 0.3, meters: 1_200)
        walk.stepCount = 1_600
        walk.moveStepCount = 1_600
        let drive = Fixture.part(.automotive, start: Fixture.date(2026, 2, 1, 9), hours: 1, meters: 30_000)
        var source = Fixture.source(parts: [walk, drive])

        let steps = try XCTUnwrap(stats(source).steps)
        XCTAssertEqual(steps.count, 1_600)
        XCTAssertEqual(steps.walkingMeters, 1_200, accuracy: 0.1)
        XCTAssertEqual(steps.since, Fixture.date(2026, 3, 5))

        source.healthSteps = YearReviewSource.HealthSteps(count: 9_000, walkingMeters: 7_000)
        let health = try XCTUnwrap(stats(source).steps)
        XCTAssertEqual(health.count, 9_000)
        XCTAssertNil(health.since)

        XCTAssertNil(stats(Fixture.source(parts: [drive])).steps)
    }

    func testAnEmptyYearIsAllZeros() {
        let result = stats(Fixture.source())

        XCTAssertEqual(result.year, 2026)
        XCTAssertEqual(result.activeDays, 0)
        XCTAssertEqual(result.groundMeters, 0)
        XCTAssertTrue(result.modes.isEmpty)
        XCTAssertTrue(result.cities.isEmpty)
        XCTAssertTrue(result.air.flights.isEmpty)
        XCTAssertNil(result.air.topRoute)
        XCTAssertNil(result.rhythm)
        XCTAssertNil(result.steps)
        XCTAssertEqual(result.monthlyGroundMeters, Array(repeating: 0, count: 12))
        XCTAssertEqual(result.confidence.questionsOpen, 0)
    }

    // MARK: Stores

    func testAnswersRoundTripThroughTheirFile() {
        let directory = Fixture.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        XCTAssertEqual(YearReviewAnswerStore.load(year: 2026, directory: directory), YearReviewAnswers(year: 2026))

        var answers = YearReviewAnswers(year: 2026)
        answers.flights = ["air-one": true, "air-two": false]
        answers.tripGroups = [
            "group-2026-VN-mid": .mode(.init(id: "motorbike", label: "Motorbike", symbol: "scooter")),
            "group-2026-TH-fast": .notTrips,
            "group-2026-GT-slow": .unsure
        ]
        answers.leavesOutDrift = true
        answers.cityNames = ["VN|ho chi minh city": "Saigon"]
        answers.hiddenCityIDs = ["VN|hue"]
        answers.answeredQuestionIDs = ["flights-2026", "drift-2026"]
        YearReviewAnswerStore.save(answers, directory: directory)

        XCTAssertEqual(YearReviewAnswerStore.load(year: 2026, directory: directory), answers)
        // Each year has its own file.
        XCTAssertEqual(YearReviewAnswerStore.load(year: 2025, directory: directory), YearReviewAnswers(year: 2025))
    }

    func testRegionsCoverTheCountriesTheStoryGroups() {
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "vn"), "Asia")
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "TH"), "Asia")
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "TW"), "Asia")
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "GT"), "North America")
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "SV"), "North America")
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "US"), "North America")
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "BR"), "South America")
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "DE"), "Europe")
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "KE"), "Africa")
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "NZ"), "Oceania")
        XCTAssertEqual(YearReviewRegions.region(forCountryCode: "ZZ"), YearReviewRegions.other)
    }
}
