import CoreLocation
import Foundation
import SwiftData

/// The data side of the year in review: reads the timeline once, then turns that reading,
/// the confirmed flights and the person's answers into questions and stats.
///
/// Only `loadSource` touches the store. `questions` and `stats` are pure, so the flow can
/// call them again after every answer without reading anything.
enum YearReviewEngine {
    /// Reads the year and the year before it (for the deltas) on a context of its own, off
    /// the main thread, and copies everything out as values.
    static func loadSource(from container: ModelContainer, year: Int, now: Date = .now) async throws -> YearReviewSource {
        let calendar = Calendar.current
        return try await Task.detached(priority: .userInitiated) {
            try YearReviewSourceLoader.load(from: container, year: year, now: now, calendar: calendar)
        }.value
    }

    /// The questions worth asking, largest impact first: at most
    /// `YearReviewRules.maximumQuestions`, none under `minimumQuestionImpact`, none whose
    /// id is in `answers.answeredQuestionIDs`.
    static func questions(
        for source: YearReviewSource,
        flights: [ConfirmedFlight],
        answers: YearReviewAnswers
    ) -> [YearReviewQuestion] {
        YearReviewQuestionBuilder.build(source: source, flights: flights, answers: answers, now: .now)
    }

    static func stats(
        for source: YearReviewSource,
        flights: [ConfirmedFlight],
        answers: YearReviewAnswers,
        now: Date = .now
    ) -> YearReviewStats {
        YearReviewStatsBuilder.build(source: source, flights: flights, answers: answers, now: now)
    }
}

/// Reads the year's trips and stays on a private context, never from a view's rows.
///
/// The stay rebuild retires and replaces trips on its own context after every batch of
/// fixes, and a row another context deleted aborts the process when it is touched. So
/// this follows `InsightsSourceLoader`: a fresh context, fetches that leave retired rows
/// out and prefetch the relationships they follow, and every value copied at once. Nothing
/// here is held across an await, and nothing is written.
enum YearReviewSourceLoader {
    private struct PlaceFacts {
        var name: String
        var latitude: Double
        var longitude: Double
        var cityName: String?
        var countryCode: String?
        var timeZone: TimeZone?
    }

    static func load(
        from container: ModelContainer,
        year: Int,
        now: Date = .now,
        calendar: Calendar = .current
    ) throws -> YearReviewSource {
        var source = YearReviewSource(year: year, calendar: calendar)
        source.infersFlights = AutomaticTransportModes.load().allows(.plane)
        guard let yearStart = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let previousStart = calendar.date(from: DateComponents(year: year - 1, month: 1, day: 1)),
              let yearEnd = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else {
            return source
        }
        // A day is filed where it happened, which can sit a day off the phone's calendar
        // either way; the margin is trimmed below by each row's own day.
        let from = previousStart.addingTimeInterval(-3 * 86_400)
        let through = yearEnd.addingTimeInterval(3 * 86_400)

        let context = ModelContext(container)
        context.autosaveEnabled = false

        // Photos first, grouped by the stay they belong to.
        let photoFrom = yearStart.addingTimeInterval(-86_400)
        let photoThrough = yearEnd.addingTimeInterval(86_400)
        var photoFetch = FetchDescriptor<PhotoAttachment>(
            predicate: #Predicate { $0.capturedAt >= photoFrom && $0.capturedAt < photoThrough },
            sortBy: [SortDescriptor(\.capturedAt)]
        )
        photoFetch.relationshipKeyPathsForPrefetching = [\.visitPlace]
        var photosByStay: [UUID: [YearReviewSource.Photo]] = [:]
        for photo in try context.fetch(photoFetch) {
            guard let stayID = photo.visitPlace?.id, !photo.assetLocalIdentifier.isEmpty else { continue }
            photosByStay[stayID, default: []].append(YearReviewSource.Photo(
                assetID: photo.assetLocalIdentifier,
                capturedAt: photo.capturedAt,
                latitude: photo.latitude,
                longitude: photo.longitude
            ))
        }

        // Stays.
        var visitFetch = FetchDescriptor<VisitPlace>(
            predicate: #Predicate { $0.arrivalDate >= from && $0.arrivalDate < through && $0.dayTimeline != nil },
            sortBy: [SortDescriptor(\.arrivalDate)]
        )
        visitFetch.relationshipKeyPathsForPrefetching = [\.dayTimeline, \.knownPlace]
        var stays: [YearReviewSource.Stay] = []
        var places: [UUID: PlaceFacts] = [:]
        var firstZoneOfDay: [PersistentIdentifier: TimeZone] = [:]
        for visit in try context.fetch(visitFetch) {
            guard let day = visit.dayTimeline else { continue }
            let record = InsightsVisitRecord(visit)
            let resolved = VisitGeography.resolve(record)
            let zone = PlaceTimeZone.timeZone(at: visit.coordinate)
            let name = visit.timelineTitle
            let stayID = visit.id
            let category = KnownPlaceCategory(stored: visit.knownPlace?.category)

            let dayID = day.persistentModelID
            if firstZoneOfDay[dayID] == nil, let zone { firstZoneOfDay[dayID] = zone }
            places[stayID] = PlaceFacts(
                name: name,
                latitude: visit.latitude,
                longitude: visit.longitude,
                cityName: resolved.cityName,
                countryCode: resolved.countryCode,
                timeZone: zone
            )

            var photos: [YearReviewSource.Photo] = []
            if category != .home, category != .work, let attached = photosByStay[stayID] {
                photos = thinned(attached, limit: YearReviewTuning.photosPerStay)
            }
            stays.append(YearReviewSource.Stay(
                id: stayID,
                dayStart: day.calendarDate(in: calendar),
                arrival: visit.arrivalDate,
                departure: visit.departureDate,
                latitude: visit.latitude,
                longitude: visit.longitude,
                name: name,
                countryCode: record.countryCode,
                locality: record.locality,
                administrativeArea: record.administrativeArea,
                categoryRaw: category?.rawValue,
                photos: photos
            ))
        }

        // Trips, one entry per way each was taken.
        var moveFetch = FetchDescriptor<MoveSegment>(
            predicate: #Predicate { $0.startDate >= from && $0.startDate < through && $0.dayTimeline != nil },
            sortBy: [SortDescriptor(\.startDate)]
        )
        moveFetch.relationshipKeyPathsForPrefetching = [\.dayTimeline, \.startPlace, \.endPlace]
        var parts: [YearReviewSource.Part] = []
        for move in try context.fetch(moveFetch) {
            guard let day = move.dayTimeline else { continue }
            let dayStart = day.calendarDate(in: calendar)
            let dayYear = calendar.component(.year, from: dayStart)
            guard dayYear == year || dayYear == year - 1 else { continue }

            let start = move.startPlace.map { facts(for: $0, known: places) }
            let end = move.endPlace.map { facts(for: $0, known: places) }
            // The clock of the stop the trip left from; a trip that left from no stop
            // reads on the clock of the day's first stay, as Insights does.
            let zone = start?.timeZone ?? firstZoneOfDay[day.persistentModelID]

            let moveID = move.id
            let modeSourceRaw = move.transportModeSource.rawValue
            let originRaw = move.origin.rawValue
            let reviewStateRaw = move.reviewState.rawValue
            let moveStepCount = move.stepCount
            let breakdown = move.modeBreakdown
            for (index, part) in breakdown.enumerated() {
                let isFirst = index == 0
                let isLast = index == breakdown.count - 1
                parts.append(YearReviewSource.Part(
                    moveID: moveID,
                    partIndex: index,
                    dayStart: dayStart,
                    start: part.start,
                    end: part.end,
                    duration: part.duration,
                    meters: max(part.distanceMeters, 0),
                    modeRaw: part.mode.rawValue,
                    modeSourceRaw: modeSourceRaw,
                    originRaw: originRaw,
                    reviewStateRaw: reviewStateRaw,
                    isCorrected: part.isCorrected ?? false,
                    // Finding this means reading every fix of every trip; see the type's note.
                    hasHealthWorkout: false,
                    stepCount: part.stepCount,
                    moveStepCount: moveStepCount,
                    startLatitude: start?.latitude,
                    startLongitude: start?.longitude,
                    startName: isFirst ? start?.name : breakdown[index - 1].endName,
                    startCityName: start?.cityName,
                    startCountryCode: start?.countryCode,
                    endLatitude: end?.latitude,
                    endLongitude: end?.longitude,
                    endName: isLast ? end?.name : part.endName,
                    endCityName: end?.cityName,
                    endCountryCode: end?.countryCode,
                    timeZone: zone
                ))
            }
        }

        source.stays = stays
        source.parts = parts
        source.privacyZones = PrivacyZoneResolver.zones(from: PrivacyZoneResolver.loadPlaces(from: context))
        return source
    }

    /// What a trip needs to know about the stop at one of its ends. A stop read above is
    /// looked up; one outside the range is read from its own stored fields only, so
    /// nothing is followed that the fetch did not prefetch.
    private static func facts(for place: VisitPlace, known: [UUID: PlaceFacts]) -> PlaceFacts {
        if let facts = known[place.id] { return facts }
        var record = InsightsVisitRecord(countryCode: place.countryCode, locality: place.locality)
        record.administrativeArea = place.administrativeArea
        record.latitude = place.latitude
        record.longitude = place.longitude
        let resolved = VisitGeography.resolve(record)
        return PlaceFacts(
            name: place.displayTitle,
            latitude: place.latitude,
            longitude: place.longitude,
            cityName: resolved.cityName,
            countryCode: resolved.countryCode,
            timeZone: PlaceTimeZone.timeZone(at: place.coordinate)
        )
    }

    /// At most `limit` photos, spread over the stay.
    private static func thinned(_ photos: [YearReviewSource.Photo], limit: Int) -> [YearReviewSource.Photo] {
        guard photos.count > limit, limit > 0 else { return photos }
        let step = Double(photos.count) / Double(limit)
        return (0..<limit).map { photos[min(Int(Double($0) * step), photos.count - 1)] }
    }
}

/// Apple Health's steps and walking distance for the year, a day at a time, when Moves
/// may read them. Health counts every step the phone and watch saw, walks Moves never
/// recorded as trips included, so the walking chapter prefers it.
enum YearReviewHealthLoader {
    static func load(
        year: Int,
        now: Date = .now,
        calendar: Calendar = .current,
        reader: HealthActivityReading = HealthKitActivityReader()
    ) async -> YearReviewStats.HealthYear? {
        guard reader.isAvailable,
              let yearStart = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let yearEnd = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else { return nil }
        let end = min(yearEnd, now)
        guard end > yearStart else { return nil }

        var monthlyMeters = Array(repeating: 0.0, count: 12)
        var monthlySteps = Array(repeating: 0.0, count: 12)
        var daysWithSteps = 0
        var bestDay: Date?
        var bestSteps = 0.0
        var anything = false
        // A month at a time: Health may only let Moves read from some date on, and the
        // months before it answer "unknown" without spoiling the rest.
        for month in 0..<12 {
            guard let start = calendar.date(byAdding: .month, value: month, to: yearStart), start < end,
                  let next = calendar.date(byAdding: .month, value: 1, to: start) else { continue }
            let interval = DateInterval(start: start, end: min(next, end))
            guard case .buckets(let buckets) = await reader.buckets(in: interval, minutes: 24 * 60) else { continue }
            for bucket in buckets {
                monthlyMeters[month] += max(bucket.meters, 0)
                monthlySteps[month] += max(bucket.steps, 0)
                if bucket.steps > 0 {
                    daysWithSteps += 1
                    anything = true
                }
                if bucket.steps > bestSteps {
                    bestSteps = bucket.steps
                    bestDay = bucket.start
                }
            }
        }
        guard anything else { return nil }
        return YearReviewStats.HealthYear(
            monthlyMeters: monthlyMeters,
            monthlySteps: monthlySteps,
            steps: Int(monthlySteps.reduce(0, +).rounded()),
            meters: monthlyMeters.reduce(0, +),
            daysWithSteps: daysWithSteps,
            bestDay: bestDay,
            bestDaySteps: Int(bestSteps.rounded())
        )
    }
}
