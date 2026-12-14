import CoreLocation
import SwiftData
import XCTest
@testable import Moves

/// The one part of the year in review that reads the store. The rows are made up.
@MainActor
final class YearReviewSourceLoaderTests: XCTestCase {
    private let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// Noon UTC, so the day is the same date on any Mac's clock.
    private func noon(_ year: Int, _ month: Int, _ day: Int, plusMinutes minutes: Int = 0) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
            .addingTimeInterval(TimeInterval(minutes * 60))
    }

    func testLoadSourceCopiesTheYearsTripsAndStays() async throws {
        let (context, container) = try makeStore()

        let day = DayTimeline(dayStart: noon(2026, 6, 10))
        context.insert(day)

        let home = KnownPlace(name: "Canal house", latitude: 52.37, longitude: 4.89)
        home.category = "home"
        home.locality = "Amsterdam"
        home.countryCode = "NL"
        context.insert(home)

        let first = insertVisit(in: context, day: day, arrival: noon(2026, 6, 10, plusMinutes: -180), departure: noon(2026, 6, 10), label: "Canal house")
        first.knownPlace = home
        let second = insertVisit(in: context, day: day, arrival: noon(2026, 6, 10, plusMinutes: 20), departure: noon(2026, 6, 10, plusMinutes: 90), label: "Market")
        let third = insertVisit(in: context, day: day, arrival: noon(2026, 6, 10, plusMinutes: 150), departure: nil, label: "Museum")

        let photo = PhotoAttachment(assetLocalIdentifier: "asset-market", capturedAt: noon(2026, 6, 10, plusMinutes: 30))
        context.insert(photo)
        photo.visitPlace = second
        let homePhoto = PhotoAttachment(assetLocalIdentifier: "asset-home", capturedAt: noon(2026, 6, 10, plusMinutes: -60))
        context.insert(homePhoto)
        homePhoto.visitPlace = first

        let walk = MoveSegment(
            dedupeKey: UUID().uuidString,
            startDate: noon(2026, 6, 10),
            endDate: noon(2026, 6, 10, plusMinutes: 20),
            transportMode: .walking,
            distanceMeters: 1_200,
            stepCount: 1_600
        )
        context.insert(walk)
        walk.dayTimeline = day
        walk.startPlace = first
        walk.endPlace = second
        walk.transportModeSource = .user

        let rideThenWalk = MoveSegment(
            dedupeKey: UUID().uuidString,
            startDate: noon(2026, 6, 10, plusMinutes: 90),
            endDate: noon(2026, 6, 10, plusMinutes: 150),
            transportMode: .automotive,
            distanceMeters: 9_000,
            stepCount: nil
        )
        context.insert(rideThenWalk)
        rideThenWalk.dayTimeline = day
        rideThenWalk.startPlace = second
        rideThenWalk.endPlace = third
        rideThenWalk.modeParts = [
            TripModePart(
                start: noon(2026, 6, 10, plusMinutes: 90),
                end: noon(2026, 6, 10, plusMinutes: 130),
                mode: .automotive,
                distanceMeters: 8_000,
                stepCount: nil,
                endName: "Tram stop"
            ),
            TripModePart(
                start: noon(2026, 6, 10, plusMinutes: 130),
                end: noon(2026, 6, 10, plusMinutes: 150),
                mode: .walking,
                distanceMeters: 1_000,
                stepCount: 1_300,
                endName: nil,
                isCorrected: true
            )
        ]

        // A trip two years back is outside what the review reads.
        let oldDay = DayTimeline(dayStart: noon(2024, 6, 10))
        context.insert(oldDay)
        let old = MoveSegment(
            dedupeKey: UUID().uuidString,
            startDate: noon(2024, 6, 10),
            endDate: noon(2024, 6, 10, plusMinutes: 30),
            transportMode: .walking,
            distanceMeters: 2_000,
            stepCount: nil
        )
        context.insert(old)
        old.dayTimeline = oldDay
        try context.save()

        let source = try await YearReviewEngine.loadSource(from: container, year: 2026)

        XCTAssertEqual(source.year, 2026)
        XCTAssertEqual(source.stays.count, 3)
        XCTAssertEqual(source.parts.count, 3)

        let homeStay = try XCTUnwrap(source.stays.first { $0.id == first.id })
        XCTAssertEqual(homeStay.name, "Canal house")
        XCTAssertEqual(homeStay.categoryRaw, "home")
        XCTAssertTrue(homeStay.isHomeOrWork)
        XCTAssertEqual(homeStay.locality, "Amsterdam")
        XCTAssertEqual(homeStay.countryCode, "NL")
        XCTAssertTrue(homeStay.photos.isEmpty, "Photos taken at home are never copied")
        XCTAssertEqual(homeStay.dayStart, day.calendarDate())

        let market = try XCTUnwrap(source.stays.first { $0.id == second.id })
        XCTAssertEqual(market.photos.map(\.assetID), ["asset-market"])
        XCTAssertEqual(market.latitude ?? 0, 52.37, accuracy: 0.0001)
        XCTAssertNil(try XCTUnwrap(source.stays.first { $0.id == third.id }).departure)

        XCTAssertEqual(source.privacyZones.map(\.id), [home.id])

        let walked = try XCTUnwrap(source.parts.first { $0.moveID == walk.id })
        XCTAssertEqual(walked.partIndex, 0)
        XCTAssertEqual(walked.modeRaw, "walking")
        XCTAssertEqual(walked.meters, 1_200, accuracy: 0.1)
        XCTAssertEqual(walked.duration, 20 * 60, accuracy: 0.1)
        XCTAssertEqual(walked.moveStepCount, 1_600)
        XCTAssertEqual(walked.modeSourceRaw, TransportModeSource.user.rawValue)
        XCTAssertTrue(walked.isConfirmed)
        XCTAssertEqual(walked.startName, "Canal house")
        XCTAssertEqual(walked.endName, "Market")
        XCTAssertEqual(walked.startLatitude ?? 0, 52.37, accuracy: 0.0001)
        XCTAssertEqual(walked.dayStart, day.calendarDate())

        let ride = source.parts.filter { $0.moveID == rideThenWalk.id }.sorted { $0.partIndex < $1.partIndex }
        XCTAssertEqual(ride.map(\.modeRaw), ["automotive", "walking"])
        XCTAssertEqual(ride.map(\.meters), [8_000, 1_000])
        XCTAssertEqual(ride.first?.startName, "Market")
        XCTAssertEqual(ride.first?.endName, "Tram stop")
        XCTAssertEqual(ride.last?.startName, "Tram stop")
        XCTAssertEqual(ride.last?.endName, "Museum")
        XCTAssertEqual(ride.map(\.isCorrected), [false, true])
        XCTAssertEqual(ride.last?.stepCount, 1_300)

        // The values stand by themselves: the engine works them out with no store.
        let stats = YearReviewEngine.stats(
            for: source,
            flights: [],
            answers: YearReviewAnswers(year: 2026),
            now: noon(2027, 1, 15)
        )
        XCTAssertEqual(stats.groundMeters, 10_200, accuracy: 0.1)
        XCTAssertEqual(stats.activeDays, 1)
        XCTAssertEqual(stats.steps?.count, 2_900)
        XCTAssertEqual(stats.modes.first?.id, "automotive")
    }

    func testLoadSourceLeavesRetiredRowsOut() async throws {
        let (context, container) = try makeStore()
        let day = DayTimeline(dayStart: noon(2026, 6, 10))
        context.insert(day)
        _ = insertVisit(in: context, day: day, arrival: noon(2026, 6, 10), departure: noon(2026, 6, 10, plusMinutes: 60), label: "Market")
        let retiredVisit = insertVisit(in: context, day: day, arrival: noon(2026, 6, 11), departure: nil, label: "Gone")
        retiredVisit.dayTimeline = nil
        let retiredMove = MoveSegment(
            dedupeKey: TimelineRetirement.dedupeKey(for: UUID()),
            startDate: noon(2026, 6, 10),
            endDate: noon(2026, 6, 10, plusMinutes: 30),
            transportMode: .walking,
            distanceMeters: 2_000,
            stepCount: nil
        )
        context.insert(retiredMove)
        try context.save()

        let source = try await YearReviewEngine.loadSource(from: container, year: 2026)

        XCTAssertEqual(source.stays.map(\.name), ["Market"])
        XCTAssertTrue(source.parts.isEmpty)
    }

    private func makeStore() throws -> (ModelContext, ModelContainer) {
        let schema = Schema(MovesTimelineSchema.models)
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)
        context.autosaveEnabled = false
        return (context, container)
    }

    private func insertVisit(
        in context: ModelContext,
        day: DayTimeline,
        arrival: Date,
        departure: Date?,
        label: String
    ) -> VisitPlace {
        let visit = VisitPlace(
            arrivalDate: arrival,
            departureDate: departure,
            latitude: 52.37,
            longitude: 4.89,
            horizontalAccuracy: 12,
            userLabel: label
        )
        context.insert(visit)
        visit.dayTimeline = day
        visit.locality = "Amsterdam"
        visit.countryCode = "NL"
        return visit
    }
}
