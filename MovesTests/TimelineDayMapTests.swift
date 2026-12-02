import CoreLocation
import SwiftData
import XCTest
@testable import Moves

final class TimelineDayMapTests: XCTestCase {
    /// Today's page opened before the day had a record kept showing "Nothing recorded yet"
    /// after the first stay was saved elsewhere. The page reloads a stand-in on any save.
    @MainActor
    func testEmptyDayPagePicksUpItsFirstStaySavedOnAnotherContext() throws {
        let schema = Schema(MovesTimelineSchema.models)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let pageContext = container.mainContext
        let today = Calendar.current.startOfDay(for: .now)
        let dayKey = DayTimeline.makeDayKey(for: today)

        let empty = try XCTUnwrap(try DayTimelinePageLoader.load(dayKey: dayKey, in: pageContext))
        XCTAssertTrue(empty.isPlaceholder)
        XCTAssertTrue(empty.day.places.isEmpty)

        let saved = expectation(forNotification: ModelContext.didSave, object: nil)
        let capture = ModelContext(container)
        let day = DayTimeline(dayStart: today)
        capture.insert(day)
        let stay = VisitPlace(arrivalDate: today.addingTimeInterval(9 * 3_600), departureDate: nil, latitude: 11.94, longitude: 108.43, horizontalAccuracy: 10, userLabel: "Cafe")
        stay.dayTimeline = day
        capture.insert(stay)
        try capture.save()
        wait(for: [saved], timeout: 2)

        // What the page does when that save arrives while it shows a stand-in.
        let reloaded = try XCTUnwrap(try DayTimelinePageLoader.load(dayKey: dayKey, in: pageContext))
        XCTAssertFalse(reloaded.isPlaceholder)
        XCTAssertEqual(reloaded.day.places.map(\.userLabel), ["Cafe"])
    }

    /// A launch-time fix that became a second stay at the same place, right after the first
    /// with no trip between, shows as one row that says it covers two stays.
    @MainActor
    func testBackToBackStaysAtOnePlaceShareARow() throws {
        let schema = Schema(MovesTimelineSchema.models)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(container)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let first = VisitPlace(arrivalDate: base, departureDate: base.addingTimeInterval(3_600), latitude: 11.94, longitude: 108.43, horizontalAccuracy: 10, userLabel: "Resort")
        let second = VisitPlace(arrivalDate: base.addingTimeInterval(7_200), departureDate: nil, latitude: 11.9401, longitude: 108.4301, horizontalAccuracy: 10, userLabel: "Resort")
        let elsewhere = VisitPlace(arrivalDate: base.addingTimeInterval(9_000), departureDate: nil, latitude: 11.95, longitude: 108.45, horizontalAccuracy: 10, userLabel: "Market")
        [first, second, elsewhere].forEach(context.insert)

        var entries: [TimelineEntry] = [.place(first), .place(second), .place(elsewhere)]
        let repeats = TimelineRepeatedStays.fold(&entries)

        XCTAssertEqual(entries.map(\.id), [TimelineEntry.place(first).id, TimelineEntry.place(elsewhere).id])
        let repeated = try XCTUnwrap(repeats[first.id])
        XCTAssertEqual(repeated.count, 2)
        XCTAssertNil(repeated.departure)
        // While a trip is followed, the combined row reads as ended when it set off.
        let text = TimelineStayPresentation.subtitle(
            arrival: first.arrivalDate,
            departure: first.departureDate,
            followedTripStart: base.addingTimeInterval(8_000),
            repeated: repeated
        )
        XCTAssertTrue(text.contains("2 stays"), text)
        XCTAssertTrue(text.hasPrefix("Stayed"), text)
    }

    func testTripInProgressKeepsItsRowIdentityAsFixesArrive() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let early = LiveRouteTrackingSnapshot(startDate: start, latestDate: start.addingTimeInterval(60), sampleCount: 2, distanceMeters: 80, coordinates: [], isFollowedTrip: true)
        let later = LiveRouteTrackingSnapshot(startDate: start, latestDate: start.addingTimeInterval(600), sampleCount: 20, distanceMeters: 840, coordinates: [], isFollowedTrip: true)
        XCTAssertEqual(TimelineEntry.liveRoute(early).id, TimelineEntry.liveRoute(later).id)
        XCTAssertEqual(TimelineEntry.liveRoute(early).mapSelection, TimelineEntry.liveRoute(later).mapSelection)
        XCTAssertEqual(TimelineEntry.liveRoute(later).startDate, start)
        XCTAssertEqual(TimelineLiveTrip.mode(for: later), .walking)
        // Elapsed time keeps counting between fixes.
        let progress = TimelineLiveTrip.progressText(for: later, now: start.addingTimeInterval(1_200))
        XCTAssertTrue(progress.contains("20"), progress)
    }

    func testOpenStayReadsAsEndedWhileATripIsFollowed() {
        let arrival = Date(timeIntervalSince1970: 1_000_000)
        let tripStart = arrival.addingTimeInterval(2 * 3_600 + 2 * 60)
        let followed = TimelineStayPresentation.subtitle(arrival: arrival, departure: nil, followedTripStart: tripStart, repeated: nil)
        XCTAssertTrue(followed.hasPrefix("Stayed"), followed)
        XCTAssertEqual(
            TimelineStayPresentation.subtitle(arrival: arrival, departure: nil, followedTripStart: nil, repeated: nil),
            "In progress"
        )
        // A trip that set off before the stay began does not close it.
        XCTAssertEqual(
            TimelineStayPresentation.subtitle(arrival: arrival, departure: nil, followedTripStart: arrival.addingTimeInterval(-60), repeated: nil),
            "In progress"
        )
    }

    /// The night of 2026-12-01 in Saigon: a walk from 10:50 PM to 12:09 AM, a photo stop,
    /// then a walk that ended in a taxi home. The next day opens with the walk that ran past
    /// midnight, the walk and the taxi are rows of their own, and the Walk filter keeps the
    /// walking part of the line while dropping the ride.
    @MainActor
    func testWalkPastMidnightShowsOnBothDaysAndATaxiAfterItIsItsOwnPart() throws {
        let schema = Schema(MovesTimelineSchema.models)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = container.mainContext
        let saigon = try XCTUnwrap(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = saigon
        func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        let firstDay = DayTimeline(containing: at(1, 12, 0), in: saigon)
        let secondDay = DayTimeline(containing: at(2, 12, 0), in: saigon)
        [firstDay, secondDay].forEach(context.insert)

        let apartments = VisitPlace(arrivalDate: at(1, 22, 38), departureDate: at(1, 22, 50), latitude: 10.7599, longitude: 106.6995, horizontalAccuracy: 10, userLabel: "Millennium Apartments")
        let riverside = VisitPlace(arrivalDate: at(2, 0, 9), departureDate: at(2, 0, 18), latitude: 10.7631, longitude: 106.7386, horizontalAccuracy: 10, userLabel: "Tan Thuan")
        let home = VisitPlace(arrivalDate: at(2, 1, 30), departureDate: nil, latitude: 10.7095, longitude: 106.7080, horizontalAccuracy: 10, userLabel: "Home")
        apartments.dayTimeline = firstDay
        riverside.dayTimeline = secondDay
        home.dayTimeline = secondDay
        [apartments, riverside, home].forEach(context.insert)

        let lateWalk = MoveSegment(dedupeKey: "late-walk", startDate: at(1, 22, 50), endDate: at(2, 0, 9), transportMode: .walking, distanceMeters: 5_927, stepCount: 8_000)
        lateWalk.startPlace = apartments
        lateWalk.endPlace = riverside
        lateWalk.dayTimeline = firstDay
        let walkThenTaxi = MoveSegment(dedupeKey: "walk-taxi", startDate: at(2, 0, 18), endDate: at(2, 1, 30), transportMode: .automotive, distanceMeters: 9_650, stepCount: 5_327)
        walkThenTaxi.startPlace = riverside
        walkThenTaxi.endPlace = home
        walkThenTaxi.dayTimeline = secondDay
        walkThenTaxi.modeParts = [
            TripModePart(start: at(2, 0, 18), end: at(2, 1, 14), mode: .walking, distanceMeters: 4_168, stepCount: 4_949, endName: "Nguyen Van Linh"),
            TripModePart(start: at(2, 1, 14), end: at(2, 1, 30), mode: .automotive, distanceMeters: 5_482, stepCount: 378),
        ]
        [lateWalk, walkThenTaxi].forEach(context.insert)
        try context.save()

        // The next day shows the walk that ran past midnight; the day it set off keeps it too.
        XCTAssertEqual(secondDay.carriedOverMoves.map(\.id), [lateWalk.id])
        XCTAssertEqual(secondDay.storylineMoves.map(\.id), [lateWalk.id, walkThenTaxi.id])
        XCTAssertTrue(firstDay.carriedOverMoves.isEmpty)
        XCTAssertEqual(firstDay.storylineMoves.map(\.id), [lateWalk.id])

        // The walk and the taxi are rows of their own, each selecting its own part.
        let rows = TimelineEntry.rows(for: walkThenTaxi)
        XCTAssertEqual(rows.count, 2)
        XCTAssertNotEqual(rows[0].id, rows[1].id)
        XCTAssertEqual(rows.map(\.mapSelection), [.movePart(walkThenTaxi.id, 0), .movePart(walkThenTaxi.id, 1)])
        XCTAssertEqual(rows.map(\.startDate), [at(2, 0, 18), at(2, 1, 14)])
        XCTAssertEqual(rows.map(\.iconName), [TransportMode.walking.symbolName, TransportMode.automotive.symbolName])
        XCTAssertEqual(TimelineEntry.rows(for: lateWalk).map(\.id), [TimelineEntry.move(lateWalk).id])

        // The line splits where the mode changed: the Walk filter keeps the walk.
        let line = RenderedRoute(
            id: walkThenTaxi.id.uuidString,
            coordinates: (0...10).map { CLLocationCoordinate2D(latitude: 10.76 - Double($0) * 0.005, longitude: 106.738) },
            usesHighAccuracyRouteTracking: false,
            usesHealthWorkoutRoute: false,
            transportMode: .automotive,
            modeSpans: RouteModeSpan.spans(for: walkThenTaxi.modeParts)
        )
        var content = TimelineDayMapContent()
        content.routes = [line]
        let walking = content.displayedRoutes(filteredModes: [.walking])
        XCTAssertEqual(walking.map(\.transportMode), [.walking])
        XCTAssertEqual(walking.first?.partIndex, 0)
        XCTAssertEqual(walking.first?.moveID, walkThenTaxi.id.uuidString)
        let all = content.displayedRoutes(filteredModes: [])
        XCTAssertEqual(all.map(\.transportMode), [.walking, .automotive])
        // The parts meet, and together cover the whole line.
        XCTAssertEqual(all[0].coordinates.last?.latitude, all[1].coordinates.first?.latitude)
        XCTAssertEqual(all.map(\.coordinates.count).reduce(0, +), line.coordinates.count + 1)
        XCTAssertTrue(TimelineMapSelection.movePart(walkThenTaxi.id, 0).selects(all[0]))
        XCTAssertFalse(TimelineMapSelection.movePart(walkThenTaxi.id, 0).selects(all[1]))
        XCTAssertTrue(all.allSatisfy(TimelineMapSelection.move(walkThenTaxi.id).selects))
    }
}
