import CoreLocation
import EventKit
import SwiftData
import XCTest
@testable import Moves

final class TimelineTabTests: XCTestCase {
    @MainActor
    func testDisabledCalendarSyncDoesNotOpenEventKitOnLaunch() async throws {
        let suite = "MovesCalendarTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let schema = Schema(MovesTimelineSchema.models)
        let container = try ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let sync = MovesCalendarSync(container: container, defaults: defaults) {
            XCTFail("A capture-only wake should not open EventKit")
            return EKEventStore()
        }
        XCTAssertFalse(sync.isEnabled)
        sync.schedule()
        await sync.sync()
    }

    @MainActor
    func testCalendarSyncUpdatesDeduplicatesAndLeavesUnrelatedEventsAlone() async throws {
        #if targetEnvironment(simulator)
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            throw XCTSkip("Calendar integration test needs simulator calendar permission")
        }
        let events = EKEventStore()
        guard let source = events.sources.first(where: { $0.sourceType == .local }) else {
            throw XCTSkip("No local simulator calendar account")
        }
        let suite = "MovesCalendarTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let schema = Schema(MovesTimelineSchema.models)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(container)
        let start = Date.now.addingTimeInterval(-7_200)
        let visit = VisitPlace(arrivalDate: start, departureDate: start.addingTimeInterval(600), latitude: 0, longitude: 0, horizontalAccuracy: 10)
        visit.userLabel = "Test visit"
        context.insert(visit)
        try context.save()
        let sync = MovesCalendarSync(container: container, defaults: defaults)
        XCTAssertFalse(sync.isEnabled)
        await sync.enable(sourceID: source.sourceIdentifier, from: start.addingTimeInterval(-1))
        XCTAssertNil(sync.message)
        let calendarID = try XCTUnwrap(defaults.string(forKey: "calendarSync.calendarID"))
        events.refreshSourcesIfNecessary()
        let calendar = try XCTUnwrap(events.calendar(withIdentifier: calendarID))
        defer { try? events.removeCalendar(calendar, commit: true) }
        func copies() -> [EKEvent] {
            events.events(matching: events.predicateForEvents(withStart: start.addingTimeInterval(-60), end: .now, calendars: [calendar]))
        }
        XCTAssertEqual(copies().count, 1)
        visit.userLabel = "Corrected visit"
        try context.save()
        await sync.sync()
        await sync.sync()
        XCTAssertEqual(copies().count, 1)
        XCTAssertEqual(copies().first?.title, "Corrected visit")
        let personal = EKEvent(eventStore: events)
        personal.calendar = calendar
        personal.title = "Personal event"
        personal.startDate = start
        personal.endDate = start.addingTimeInterval(300)
        try events.save(personal, span: .thisEvent)
        context.delete(visit)
        try context.save()
        await sync.sync()
        XCTAssertEqual(copies().map(\.title), ["Personal event"])
        sync.disable()
        await sync.sync()
        XCTAssertEqual(copies().map(\.title), ["Personal event"])
        #else
        throw XCTSkip("Calendar integration test only writes synthetic data in a simulator")
        #endif
    }

    func testAdaptiveLayoutKeepsBothPanesUsableAcrossPhoneAndTabletSizes() {
        for size in [CGSize(width: 402, height: 874), CGSize(width: 466, height: 678), CGSize(width: 500, height: 800)] {
            XCTAssertFalse(LandscapeLayoutSettings.usesSplitLayout(size))
        }
        for size in [CGSize(width: 874, height: 402), CGSize(width: 626, height: 890), CGSize(width: 890, height: 626), CGSize(width: 1024, height: 768)] {
            XCTAssertTrue(LandscapeLayoutSettings.usesSplitLayout(size))
            XCTAssertGreaterThanOrEqual(size.width - LandscapeLayoutSettings.controlPaneWidth(for: size), 300)
        }
    }

    func testCalendarCopiesOnlyCompletedEligibleVisitsWithoutPrivateDetails() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let visit = VisitPlace(arrivalDate: start, departureDate: start.addingTimeInterval(600), latitude: 52.52, longitude: 13.4, horizontalAccuracy: 10)
        visit.userLabel = "Coffee shop"
        visit.comment = "Private note"
        let now = start.addingTimeInterval(3_600)
        let copy = CalendarVisit(visit: visit, since: start, now: now)
        XCTAssertEqual(copy?.title, "Coffee shop")
        XCTAssertEqual(copy?.start, start)
        XCTAssertEqual(CalendarVisit.ownedID(in: copy?.url), visit.id)
        XCTAssertFalse(copy?.url.absoluteString.contains("52.52") ?? true)
        XCTAssertNil(CalendarVisit(visit: visit, since: now, now: now))
        XCTAssertNil(CalendarVisit(visit: visit, since: start, now: start))
        visit.departureDate = nil
        XCTAssertNil(CalendarVisit(visit: visit, since: start, now: now))
        visit.departureDate = now
        visit.isHiddenAsShortStop = true
        XCTAssertNil(CalendarVisit(visit: visit, since: start, now: now))
    }

    func testCalendarReconciliationPreservesOtherEventsAndRemovesOnlyOwnedCopies() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let visit = VisitPlace(arrivalDate: start, departureDate: start.addingTimeInterval(600), latitude: 0, longitude: 0, horizontalAccuracy: 10)
        let copy = try XCTUnwrap(CalendarVisit(visit: visit, since: start, now: start.addingTimeInterval(1_000)))
        let visits = [copy.id: copy]
        var seen: Set<UUID> = []
        XCTAssertEqual(CalendarEventAction.resolve(url: nil, visits: visits, seen: &seen), .keep)
        XCTAssertEqual(CalendarEventAction.resolve(url: URL(string: "https://example.com/\(copy.id)"), visits: visits, seen: &seen), .keep)
        XCTAssertEqual(CalendarEventAction.resolve(url: URL(string: "moves://place/\(copy.id)"), visits: visits, seen: &seen), .keep)
        XCTAssertEqual(CalendarEventAction.resolve(url: copy.url, visits: visits, seen: &seen), .update(copy))
        XCTAssertEqual(CalendarEventAction.resolve(url: copy.url, visits: visits, seen: &seen), .remove)
        seen.removeAll()
        XCTAssertEqual(CalendarEventAction.resolve(url: copy.url, visits: [:], seen: &seen), .remove)
    }

    func testTimelineMapTakesAboutAThirdOfThePageAndLeavesTheStorylineRoom() {
        // iPhone 18 Pro: about a third of the page, so the list shows most of the day.
        XCTAssertEqual(TimelineHeroLayout.collapsedHeight(pageHeight: 624, screenHeight: 874), 224.64, accuracy: 0.01)
        // iPhone SE: the minimum applies.
        XCTAssertEqual(TimelineHeroLayout.collapsedHeight(pageHeight: 470, screenHeight: 667), 200, accuracy: 0.01)
        // A short outer display keeps the map within 45% of the page.
        XCTAssertEqual(TimelineHeroLayout.collapsedHeight(pageHeight: 300, screenHeight: 420), 135, accuracy: 0.01)
    }

    func testActivityChipsAccountForEveryTripIncludingUnknownModes() {
        let metrics = ActivityBubbleMetrics.make(from: [
            (mode: .walking, duration: 600, distance: 800),
            (mode: .automotive, duration: 1_200, distance: 8_000),
            (mode: .unknown, duration: 300, distance: 1_800),
            (mode: .stationary, duration: 60, distance: 20),
        ])
        XCTAssertEqual(metrics.map(\.mode), [.walking, .automotive, .unknown])
        XCTAssertEqual(metrics.reduce(0) { $0 + $1.distanceMeters }, 10_620, accuracy: 0.01)
        let other = try? XCTUnwrap(metrics.last)
        XCTAssertEqual(other?.chipTitle, "Other")
        XCTAssertEqual(other?.distanceMeters ?? 0, 1_820, accuracy: 0.01)
        XCTAssertEqual(ActivityBubbleMetrics.chipMode(for: .stationary), .unknown)
        XCTAssertEqual(ActivityBubbleMetrics.chipMode(for: .running), .running)
    }

    func testOnlyStaysWithoutANameOfTheirOwnAskToBeNamed() throws {
        let schema = Schema(MovesTimelineSchema.models)
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func visit() -> VisitPlace {
            let visit = VisitPlace(arrivalDate: start, departureDate: start.addingTimeInterval(3_600), latitude: 10.77, longitude: 106.70, horizontalAccuracy: 10)
            context.insert(visit)
            return visit
        }

        let address = visit()
        address.autoLabel = "15 Tran Nhat Duat"
        XCTAssertTrue(TimelinePlaceNaming.needsName(address))

        let labelled = visit()
        labelled.userLabel = "Home"
        XCTAssertFalse(TimelinePlaceNaming.needsName(labelled))

        let learned = visit()
        let place = KnownPlace(name: "Corner café", latitude: 10.77, longitude: 106.70)
        context.insert(place)
        learned.knownPlace = place
        XCTAssertFalse(TimelinePlaceNaming.needsName(learned))

        let shortStop = visit()
        shortStop.isHiddenAsShortStop = true
        XCTAssertFalse(TimelinePlaceNaming.needsName(shortStop))
    }

    /// The Nov 25 Da Lat walk: the end stay had only a learned place, and the detail title
    /// showed its coordinates while the row showed the place.
    func testTripRowAndDetailNameEndpointsTheSameWay() throws {
        let schema = Schema(MovesTimelineSchema.models)
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let origin = VisitPlace(arrivalDate: start, departureDate: start.addingTimeInterval(600), latitude: 11.95055, longitude: 108.46148, horizontalAccuracy: 10, autoLabel: "66 Nguyen Dinh Chieu")
        let resort = VisitPlace(arrivalDate: start.addingTimeInterval(5_000), departureDate: nil, latitude: 11.94329, longitude: 108.42534, horizontalAccuracy: 10)
        let known = KnownPlace(name: "Ana Mandara Villas Dalat Resort & Spa", latitude: 11.9452, longitude: 108.4237)
        [origin, resort].forEach(context.insert)
        context.insert(known)
        let walk = MoveSegment(dedupeKey: "walk", startDate: start.addingTimeInterval(600), endDate: start.addingTimeInterval(5_000), transportMode: .walking, distanceMeters: 4_000, stepCount: nil)
        context.insert(walk)
        walk.startPlace = origin
        walk.endPlace = resort

        XCTAssertEqual(walk.timelineTitle, "66 Nguyen Dinh Chieu to 11.94329, 108.42534", "Coordinates only when nothing is known")

        resort.knownPlace = known
        XCTAssertEqual(walk.timelineTitle, "66 Nguyen Dinh Chieu to Ana Mandara Villas Dalat Resort & Spa")
        XCTAssertEqual(TimelineEntry.move(walk).titleText, walk.timelineTitle)
        XCTAssertEqual(TimelineEntry.place(resort).titleText, resort.timelineTitle)
    }

    func testOnlyStaysAndTripsOpenADetailScreen() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let stay = VisitPlace(arrivalDate: start, departureDate: nil, latitude: 0, longitude: 0, horizontalAccuracy: 10)
        XCTAssertTrue(TimelineEntry.place(stay).hasDetailScreen)
        XCTAssertFalse(TimelineEntry.start(place: stay, timestamp: start).hasDetailScreen)
        XCTAssertFalse(TimelineEntry.hiddenStops(HiddenStopsCluster(places: [stay])).hasDetailScreen)
    }

    func testActivityChipTitlesAreSentenceCase() {
        XCTAssertEqual(TransportMode.walking.chipTitle, "Walk")
        XCTAssertEqual(TransportMode.automotive.chipTitle, "Drive")
        XCTAssertEqual(TransportMode.running.chipTitle, "Run")
        XCTAssertEqual(TransportMode.cycling.chipTitle, "Bike")
    }

    func testOpenDepartureIsOnlyOfferedWhenNothingStartsAfterTheVisit() throws {
        let schema = Schema(MovesTimelineSchema.models)
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let earlier = VisitPlace(
            arrivalDate: date(9, 0),
            departureDate: date(10, 0),
            latitude: 52.52,
            longitude: 13.40,
            horizontalAccuracy: 10
        )
        let latest = VisitPlace(
            arrivalDate: date(12, 0),
            departureDate: nil,
            latitude: 52.53,
            longitude: 13.41,
            horizontalAccuracy: 10
        )
        // A live stay or trip is always on a day.
        let day = DayTimeline(dayStart: date(9, 0))
        context.insert(day)
        context.insert(earlier)
        context.insert(latest)
        earlier.dayTimeline = day
        latest.dayTimeline = day
        try context.save()

        XCTAssertEqual(EditTimesRules.nextItemStart(after: earlier, in: context), date(12, 0))
        XCTAssertNil(EditTimesRules.nextItemStart(after: latest, in: context))

        let laterMove = MoveSegment(
            dedupeKey: "later-move",
            startDate: date(13, 0),
            endDate: date(13, 30),
            transportMode: .walking,
            distanceMeters: 800,
            stepCount: nil
        )
        context.insert(laterMove)
        laterMove.dayTimeline = day
        try context.save()

        XCTAssertEqual(EditTimesRules.nextItemStart(after: latest, in: context), date(13, 0))
    }

    func testWidgetSnapshotFromAnotherDayReadsAsAnEmptyToday() {
        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        func snapshot(for day: Date) -> TimelineWidgetSnapshot {
            TimelineWidgetSnapshot(
                generatedAt: day,
                dayKey: DayTimeline.makeDayKey(for: day),
                dayTitle: "Published",
                totalDistanceMeters: 4_200,
                visitedLocationCount: 3,
                moveCount: 2,
                transportMetrics: [],
                routePoints: [TimelineWidgetRoutePoint(latitude: 52.52, longitude: 13.40)]
            )
        }

        XCTAssertEqual(TimelineWidgetSnapshot.dayKey(for: now), DayTimeline.makeDayKey(for: now))

        let current = snapshot(for: now).forDisplay(now: now)
        XCTAssertEqual(current.dayTitle, "Published")
        XCTAssertEqual(current.moveCount, 2)

        let stale = snapshot(for: yesterday).forDisplay(now: now)
        XCTAssertEqual(stale.dayKey, DayTimeline.makeDayKey(for: now))
        XCTAssertEqual(stale.totalDistanceMeters, 0)
        XCTAssertEqual(stale.visitedLocationCount, 0)
        XCTAssertEqual(stale.moveCount, 0)
        XCTAssertTrue(stale.routePoints.isEmpty)
    }

    func testActivityChipRowStaysCompact() {
        XCTAssertEqual(ActivityChipSizing.rowHeight, 40)
        XCTAssertLessThanOrEqual(StorylineCompactMetrics.hiddenStopRowHeight, 28)
        XCTAssertLessThanOrEqual(StorylineCompactMetrics.shortStopRowHeight, 28)
    }

    func testCompactDurationUsesLessThanOneMinuteBelowSixtySeconds() {
        XCTAssertEqual(DurationFormatter.compactText(for: 0), "<1m")
        XCTAssertEqual(DurationFormatter.compactText(for: 45), "<1m")
        XCTAssertNotEqual(DurationFormatter.compactText(for: 120), "<1m")
    }

    func testHiddenStopCaptionIsASingleQuietLine() {
        let stop = VisitPlace(
            arrivalDate: date(8, 59),
            departureDate: date(9, 1),
            latitude: 10.76,
            longitude: 106.70,
            horizontalAccuracy: 10
        )
        let cluster = HiddenStopsCluster(places: [stop])
        XCTAssertEqual(cluster.collapsedCaption, "· \(DurationFormatter.compactText(for: 120))")
        XCTAssertFalse(cluster.collapsedCaption.localizedCaseInsensitiveContains("tap to show"))
        XCTAssertFalse(cluster.collapsedCaption.localizedCaseInsensitiveContains("hidden"))
    }

    func testMomentJumpTargetMapsAVisit() {
        let visit = VisitPlace(
            arrivalDate: date(9, 0),
            departureDate: date(10, 0),
            latitude: 52.52,
            longitude: 13.40,
            horizontalAccuracy: 10
        )
        let result = TimelineLocator.locate(at: date(9, 30), visits: [visit], moves: [])
        let target = TimelineMomentJump.target(from: result)

        XCTAssertEqual(target?.entryID, "place-\(visit.id.uuidString)")
        XCTAssertEqual(target?.mapSelection, .place(visit.id))
        XCTAssertEqual(target?.visitID, visit.id)
        XCTAssertNil(target?.moveID)
    }

    func testMomentJumpTargetMapsAMove() {
        let start = VisitPlace(
            arrivalDate: date(8, 0),
            departureDate: date(8, 10),
            latitude: 52.50,
            longitude: 13.40,
            horizontalAccuracy: 10
        )
        let end = VisitPlace(
            arrivalDate: date(8, 40),
            departureDate: date(9, 0),
            latitude: 52.54,
            longitude: 13.44,
            horizontalAccuracy: 10
        )
        let move = MoveSegment(
            dedupeKey: "cycle",
            startDate: date(8, 10),
            endDate: date(8, 40),
            transportMode: .cycling,
            distanceMeters: 5_000,
            stepCount: nil
        )
        move.startPlace = start
        move.endPlace = end

        let result = TimelineLocator.locate(at: date(8, 25), visits: [start, end], moves: [move])
        let target = TimelineMomentJump.target(from: result)

        XCTAssertEqual(target?.entryID, "move-\(move.id.uuidString)")
        XCTAssertEqual(target?.mapSelection, .move(move.id))
        XCTAssertEqual(target?.moveID, move.id)
        XCTAssertNil(target?.visitID)
    }

    func testMomentJumpGapFallsBackToThePreviousItem() {
        let visit = VisitPlace(
            arrivalDate: date(9, 0),
            departureDate: date(10, 0),
            latitude: 52.52,
            longitude: 13.40,
            horizontalAccuracy: 10
        )
        let later = VisitPlace(
            arrivalDate: date(12, 0),
            departureDate: date(13, 0),
            latitude: 52.53,
            longitude: 13.41,
            horizontalAccuracy: 10
        )

        let result = TimelineLocator.locate(at: date(11, 0), visits: [visit, later], moves: [])
        let target = TimelineMomentJump.target(from: result)

        XCTAssertEqual(target?.entryID, "place-\(visit.id.uuidString)")
        XCTAssertEqual(target?.visitID, visit.id)
    }

    func testDeepLinkParsesAnISO8601Moment() throws {
        let url = try XCTUnwrap(URL(string: "moves://at/2026-09-20T08:32:00Z"))
        let moment = try XCTUnwrap(TimelineDeepLink.moment(from: url))

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        XCTAssertEqual(calendar.component(.year, from: moment), 2026)
        XCTAssertEqual(calendar.component(.month, from: moment), 9)
        XCTAssertEqual(calendar.component(.day, from: moment), 20)
        XCTAssertEqual(calendar.component(.hour, from: moment), 8)
        XCTAssertEqual(calendar.component(.minute, from: moment), 32)
    }

    func testDeepLinkParsesADateOnlyPath() throws {
        let url = try XCTUnwrap(URL(string: "moves://at/2026-09-20"))
        let moment = try XCTUnwrap(TimelineDeepLink.moment(from: url))
        let start = Calendar.autoupdatingCurrent.startOfDay(for: moment)
        XCTAssertEqual(moment, start)
    }

    func testDeepLinkIgnoresOtherHosts() throws {
        let url = try XCTUnwrap(URL(string: "moves://today"))
        XCTAssertNil(TimelineDeepLink.moment(from: url))
    }

    func testStorylineClockKeepsPeriodOffTheHourMinuteLine() {
        var components = Locale.Components(identifier: "en_US")
        components.hourCycle = .oneToTwelve
        let locale = Locale(components: components)
        let timeZone = TimeZone(secondsFromGMT: 0)!
        let morning = date(6, 54)

        XCTAssertTrue(StorylineClock.usesTwelveHourClock(locale: locale))
        let hourMinute = StorylineClock.hourMinuteText(from: morning, locale: locale, timeZone: timeZone)
        XCTAssertFalse(hourMinute.localizedCaseInsensitiveContains("am"))
        XCTAssertFalse(hourMinute.localizedCaseInsensitiveContains("pm"))
        XCTAssertTrue(hourMinute.contains("6"))
        XCTAssertTrue(hourMinute.contains("54"))
        XCTAssertEqual(
            StorylineClock.periodText(from: morning, locale: locale, timeZone: timeZone)?.uppercased(),
            "AM"
        )
        XCTAssertEqual(
            StorylineClock.periodText(from: date(15, 20), locale: locale, timeZone: timeZone)?.uppercased(),
            "PM"
        )
    }

    func testStorylineClockOmitsPeriodOnATwentyFourHourLocale() {
        var components = Locale.Components(identifier: "en_GB")
        components.hourCycle = .zeroToTwentyThree
        let locale = Locale(components: components)
        let timeZone = TimeZone(secondsFromGMT: 0)!

        XCTAssertFalse(StorylineClock.usesTwelveHourClock(locale: locale))
        XCTAssertNil(StorylineClock.periodText(from: date(6, 54), locale: locale, timeZone: timeZone))
        let hourMinute = StorylineClock.hourMinuteText(from: date(6, 54), locale: locale, timeZone: timeZone)
        XCTAssertTrue(hourMinute.contains("6") || hourMinute.contains("06"))
        XCTAssertTrue(hourMinute.contains("54"))
    }

    func testCollapsedHeroGradientStaysSolidModeColor() {
        let coordinates = [
            CLLocationCoordinate2D(latitude: 52.50, longitude: 13.40),
            CLLocationCoordinate2D(latitude: 52.51, longitude: 13.40),
            CLLocationCoordinate2D(latitude: 52.52, longitude: 13.40)
        ]
        let route = RenderedRoute(
            id: "walk",
            coordinates: coordinates,
            usesHighAccuracyRouteTracking: false,
            usesHealthWorkoutRoute: false,
            transportMode: .walking,
            speedFractions: [0, 0.5, 1]
        )

        let collapsed = route.strokeGradient(shadeBySpeed: false)
        XCTAssertEqual(collapsed.stops.count, 2)
        XCTAssertEqual(collapsed.stops.first?.location, 0)
        XCTAssertEqual(collapsed.stops.last?.location, 1)

        let expanded = route.strokeGradient(shadeBySpeed: true)
        XCTAssertGreaterThanOrEqual(expanded.stops.count, 2)
        XCTAssertLessThanOrEqual(expanded.stops.count, RouteGradientRendering.maximumStopCount)
    }

    /// The date picker's busiest days, from the values it reads off the main thread.
    func testActiveDayRankingOrdersEveryFilterAndOffersOnlyUsedWaysOfMoving() {
        let first = date(0, 0)
        func day(_ offset: Int, moves: [(TransportMode, Double)], places: [(Double, Double)] = []) -> InsightsDayRecord {
            let start = first.addingTimeInterval(Double(offset) * 86_400)
            return InsightsDayRecord(
                dayStart: start,
                moves: moves.map {
                    InsightsMoveRecord(startDate: start, endDate: start, duration: 0, distanceMeters: $0.1, mode: $0.0)
                },
                visits: places.map {
                    var visit = InsightsVisitRecord()
                    visit.latitude = $0.0
                    visit.longitude = $0.1
                    return visit
                }
            )
        }
        let records = [
            day(0, moves: [(.walking, 2_000), (.running, 3_000)], places: [(1, 1), (1.000_01, 1), (2, 2)]),
            day(1, moves: [(.automotive, 90_000)], places: [(1, 1)]),
            day(2, moves: [(.walking, 8_000), (.boat, 0)], places: [(1, 1), (2, 2), (3, 3)]),
            day(3, moves: []),
        ] + (4..<10).map { day($0, moves: [(.walking, 100)]) }

        let ranking = ActiveDayRanking(records)

        XCTAssertEqual(ranking.filters, [.overall, .placeCount, .onFoot, .automotive])
        XCTAssertEqual(ranking.days(for: .overall).first?.dayStart, records[1].dayStart)
        XCTAssertEqual(ranking.days(for: .placeCount).map(\.placeCount), [3, 2, 1], "stops a few meters apart are one place")
        XCTAssertEqual(ranking.days(for: .onFoot).prefix(2).map(\.dayStart), [records[2].dayStart, records[0].dayStart])
        XCTAssertEqual(ranking.days(for: .onFoot)[1].distanceMeters, 5_000)
        XCTAssertEqual(ranking.days(for: .onFoot).count, ActiveDayRanking.dayLimit)
        XCTAssertFalse(ranking.days(for: .overall).contains { $0.dayStart == records[3].dayStart })
        XCTAssertTrue(ranking.days(for: .cycling).isEmpty)
    }

    private func date(_ hour: Int, _ minute: Int) -> Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 9
        components.day = 20
        components.hour = hour
        components.minute = minute
        components.timeZone = TimeZone(secondsFromGMT: 0)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: components)!
    }
}
