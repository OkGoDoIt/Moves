import XCTest
@testable import Moves

final class DistanceProgressTests: XCTestCase {
    func testOnlyChosenActivityOnItsFiledDayAndOnlySummaryInLink() throws {
        let jan = Date(timeIntervalSince1970: 1_767_225_600)
        let dec = jan.addingTimeInterval(-86400)
        func part(_ meters: Double, _ mode: TransportMode) -> InsightsMoveRecord {
            .init(startDate: dec, endDate: jan, duration: 200, distanceMeters: meters, mode: mode)
        }
        let totals = DistanceTotals(days: [
            .init(dayStart: jan, moves: [part(2350,.walking), part(3000,.running), part(90_000,.automotive),
                                         part(-10,.walking), part(.infinity,.walking)],
                  visits: [.init(countryCode: "GB", locality: "London")]),
            .init(dayStart: dec, moves: [part(1040,.walking), part(400,.cycling)])
        ], now: jan, zone: .gmt)
        XCTAssertEqual(totals.score(for: .walking, month: 202601), 24)
        XCTAssertEqual(totals.score(for: .running, month: 202601), 30)
        XCTAssertEqual(totals.score(for: .cycling, month: 202601), 0)
        XCTAssertEqual(totals.score(for: .cycling, month: 202512), 4)
        let card = totals.card(for: .walking)
        let url = card.link(base: URL(string: "https://example.org/")!, metric: true)
        XCTAssertEqual(url.absoluteString, "https://example.org/#card=Walking.34.2025.2026&unit=km")
        XCTAssertNil(url.query)
    }

    func testCompletedLapsAndNextLapDoNotRoundUpEarly() {
        func card(_ n: Int) -> DistanceCard { .init(activity: .running, tenthsKm: n, start: 2017, end: 2026) }
        let lap = DistanceCard.lap
        XCTAssertEqual(card(0).progress, 0)
        XCTAssertEqual(card(1).percent, "<0.1%")
        XCTAssertNotEqual(card(lap - 1).percent, "100%")
        XCTAssertEqual(card(lap).progress, 1)
        XCTAssertEqual(card(lap).remaining, lap)
        XCTAssertEqual(card(lap * 2 + lap / 2).laps, 2)
        XCTAssertEqual(card(lap * 2 + lap / 2).progress, 0.5)
    }

    func testForwardedCopiesAndInvitationsCarryOnlyIntendedAccess() throws {
        let base = URL(string: "https://example.org/")!
        let initial = MonthlyCopy(activity: .walking, month: 202612)
        let one = initial.adding(name: "A+B & Zoë", score: 182)
        let updated = one.adding(name: "Sam", score: 201).adding(name: "sam", score: 29)
        let url = try XCTUnwrap(updated.url(base: base))
        XCTAssertEqual(MonthlyCopy(url: url), updated)
        XCTAssertEqual(one.entries.count, 1)
        XCTAssertEqual(updated.entries.map(\.tenthsKm), [182, 29])
        XCTAssertNil(url.query)
        XCTAssertNil(MonthlyCopy(url: URL(string: "https://example.org/#monthly=202612&mode=Walking&score=-35.A")!))
        let board = BoardLink(id: UUID(), invite: UUID())
        XCTAssertFalse(board.url(base: base, inviting: false).absoluteString.contains("invite"))
        XCTAssertTrue(board.url(base: base, inviting: true).absoluteString.contains("invite"))
        XCTAssertNil(DistanceRequest(url: URL(string: "moves://distance/create")!))
    }

    func testCustomCardsUseTheSelectedPeriodAndExposeJustOneOptionalHighlight() throws {
        let jan = Date(timeIntervalSince1970: 1_767_225_600)
        func day(_ offset: Double, _ distance: Double, _ mode: TransportMode = .walking) -> InsightsDayRecord {
            let date = jan.addingTimeInterval(offset * 86400)
            return InsightsDayRecord(dayStart: date, moves: [
                .init(startDate: date, endDate: date.addingTimeInterval(600), duration: 600,
                      distanceMeters: distance, mode: mode)
            ])
        }
        let totals = DistanceTotals(days: [
            day(3, 3000), day(1, 400), day(-1, 4000), day(0, 800), day(1, 200), day(2, 9000, .plane)
        ], now: jan.addingTimeInterval(4 * 86400), zone: .gmt)
        let month = totals.card(for: .walking, period: 202601, look: .track, highlight: .streak)
        XCTAssertEqual(month.extra, 2)
        XCTAssertEqual(month.tenthsKm, 44)
        XCTAssertEqual(totals.card(for: .walking, period: 2026, highlight: .days).extra, 3)
        XCTAssertEqual(totals.card(for: .walking, highlight: .best).extra, 40)
        XCTAssertEqual(totals.card(for: .travel, period: 202601, highlight: .time).extra, 50)
        XCTAssertEqual(totals.card(for: .travel).tenthsKm, 174)
        XCTAssertEqual(totals.card(for: .walking, period: 2025).tenthsKm, 40)
        let base = URL(string: "https://example.org/")!
        XCTAssertEqual(month.link(base: base, metric: true).fragment,
                       "card=Walking.44.2026.2026&unit=km&look=Track&month=202601&stat=streak.2")
        XCTAssertNil(totals.card(for: .walking).extra)
    }
}
