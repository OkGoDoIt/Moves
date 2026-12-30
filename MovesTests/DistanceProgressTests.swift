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
}
