import Foundation

/// Works out `YearReviewStats` from a source, the confirmed flights and the answers.
///
/// What the answers change, and what they do not:
/// - Ground distance and time, the modes, the months and the rhythm follow the answers:
///   drift the person left out and groups answered "not real trips" are gone from all of
///   them, and a group answered with a way of travel moves from unidentified to that mode.
/// - Active days and the longest streak are counted the way Insights counts them, from
///   every recorded trip (flights included), whatever was answered, so the two screens
///   never disagree about how many days the person was out.
/// - The change against last year compares recorded ground distance with recorded ground
///   distance over the same dates. Last year has no answers, so applying this year's
///   would compare a cleaned year with an uncleaned one.
/// - Steps are the recorded counts; an answer about how a trip was taken leaves them be.
enum YearReviewStatsBuilder {
    static func build(
        source: YearReviewSource,
        flights: [ConfirmedFlight],
        answers: YearReviewAnswers,
        now: Date = .now,
        airports: AirportIndex? = AirportIndex.bundled
    ) -> YearReviewStats {
        let calendar = source.calendar
        let year = source.year
        let analysis = YearReviewAnalysis(source: source, answers: answers, now: now, airports: airports)
        let resolution = YearReviewFlights.resolve(
            planeParts: analysis.planeParts,
            inferred: analysis.inferredFlights,
            ledger: flights,
            year: year,
            answers: answers,
            now: now,
            airports: airports
        )
        let places = YearReviewPlaces.build(source: source, answers: answers, now: now)
        let questions = YearReviewQuestionBuilder.build(
            analysis: analysis,
            resolution: resolution,
            places: places,
            answers: answers
        )

        // Ground totals, modes and months, after the answers.
        var drafts: [String: ModeDraft] = [:]
        var groundMeters = 0.0
        var groundSeconds: TimeInterval = 0
        var unidentifiedMeters = 0.0
        var unidentifiedSeconds: TimeInterval = 0
        var monthly = Array(repeating: 0.0, count: 12)
        var footMonthly = Array(repeating: 0.0, count: 12)
        for item in analysis.ground {
            let meters = max(item.part.meters, 0)
            let seconds = max(item.part.duration, 0)
            switch item.fate {
            case .leftOut:
                continue
            case .unidentified:
                unidentifiedMeters += meters
                unidentifiedSeconds += seconds
            case .mode(let id, let option):
                if id == "walking" || id == "running" {
                    let month = calendar.component(.month, from: item.part.dayStart)
                    if footMonthly.indices.contains(month - 1) { footMonthly[month - 1] += meters }
                }
                var draft = drafts[id] ?? ModeDraft(id: id, option: option)
                draft.meters += meters
                draft.seconds += seconds
                if item.isConfirmed {
                    draft.confirmedMeters += meters
                    draft.confirmedSeconds += seconds
                }
                drafts[id] = draft
            }
            groundMeters += meters
            groundSeconds += seconds
            let month = calendar.component(.month, from: item.part.dayStart)
            if monthly.indices.contains(month - 1) { monthly[month - 1] += meters }
        }
        let modes = drafts.values
            .map { $0.mode }
            .sorted {
                if $0.meters != $1.meters { return $0.meters > $1.meters }
                if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
                return $0.id < $1.id
            }

        // Active days and the streak: every recorded trip, as Insights.
        var distanceByDay: [Date: Double] = [:]
        for part in analysis.yearParts {
            distanceByDay[calendar.startOfDay(for: part.dayStart), default: 0] += max(part.meters, 0)
        }
        var activeDays: Set<Date> = []
        for (day, meters) in distanceByDay where InsightsSnapshotBuilder.isActiveDay(distanceMeters: meters) {
            activeDays.insert(day)
        }
        let longestStreak = InsightsSnapshotBuilder.streakCounts(
            activeDays: activeDays,
            now: now,
            calendar: calendar,
            includeCurrent: false
        ).longest

        // Against the year before, recorded against recorded.
        var groundDelta: Double?
        let previousGround = analysis.previousRawGroundMeters
        if analysis.hasPreviousTrips, previousGround > 0 {
            groundDelta = (analysis.rawGroundMeters - previousGround) / previousGround
        }
        var airDelta: Double?
        if !resolution.usesLedger {
            let found = analysis.planeParts.reduce(0.0) { $0 + max($1.meters, 0) }
                + analysis.inferredFlights.reduce(0.0) { $0 + ($1.isCertain ? $1.part.meters : 0) }
            let before = analysis.previousFlightMeters
            if before > 0 { airDelta = (found - before) / before }
        }

        let identifiedMeters = max(groundMeters - unidentifiedMeters, 0)
        let confidence = YearReviewStats.Confidence(
            identifiedGroundFraction: groundMeters > 0 ? min(identifiedMeters / groundMeters, 1) : 1,
            uncheckedFlightCount: resolution.uncheckedCount,
            ledgerOnlyFlightCount: resolution.ledgerOnlyCount,
            questionsAnswered: answers.answeredQuestionIDs.count,
            questionsOpen: questions.count
        )

        let air = YearReviewFlights.air(resolution, deltaFraction: airDelta)
        var stats = YearReviewStats(
            year: year,
            builtAt: now,
            activeDays: activeDays.count,
            longestStreakDays: longestStreak,
            groundMeters: groundMeters,
            groundSeconds: groundSeconds,
            groundDeltaFraction: groundDelta,
            modes: modes,
            unidentifiedMeters: unidentifiedMeters,
            unidentifiedSeconds: unidentifiedSeconds,
            air: air,
            steps: steps(source: source, analysis: analysis),
            countries: places.countries,
            cities: places.cities,
            monthlyGroundMeters: monthly,
            rhythm: rhythm(analysis: analysis, groundSeconds: groundSeconds),
            confidence: confidence
        )
        stats.footMonthlyMeters = footMonthly
        stats.transitCountries = Self.transits(places: places, air: air)
        return stats
    }

    /// Every country the year touched that does not count as visited: short stays, and
    /// the airports flights left from or landed at. Most hours first, airports last.
    static func transits(places: YearReviewPlaces, air: YearReviewStats.Air) -> [YearReviewStats.Transit] {
        let counted = Set(places.countries.map(\.id))
        var hours: [String: Double] = [:]
        for (code, seconds) in places.passedThroughSeconds where !counted.contains(code) {
            hours[code, default: 0] += seconds / 3600
        }
        for flight in air.flights {
            for code in [flight.from.countryCode, flight.to.countryCode].compactMap({ $0?.uppercased() })
            where !counted.contains(code) && hours[code] == nil {
                hours[code] = 0
            }
        }
        return hours
            .map { YearReviewStats.Transit(id: $0.key, name: PlacesGeography.countryName(forCountryCode: $0.key), hours: $0.value) }
            .sorted {
                if $0.hours != $1.hours { return $0.hours > $1.hours }
                return $0.name < $1.name
            }
    }

    // MARK: Modes

    private struct ModeDraft {
        var id: String
        var option: YearReviewQuestion.ModeOption?
        var meters = 0.0
        var seconds: TimeInterval = 0
        var confirmedMeters = 0.0
        var confirmedSeconds: TimeInterval = 0

        init(id: String, option: YearReviewQuestion.ModeOption?) {
            self.id = id
            self.option = option
        }

        var mode: YearReviewStats.Mode {
            var label = option?.label ?? id
            var symbol = option?.symbol ?? TransportMode.unknown.symbolName
            // A built-in mode keeps its own name and symbol, whoever put the trips there.
            if let builtIn = YearReviewDataCopy.builtInGroundMode(id) {
                label = YearReviewDataCopy.modeLabel(builtIn)
                symbol = builtIn.symbolName
            }
            var confirmed = 0.0
            if meters > 0 {
                confirmed = confirmedMeters / meters
            } else if seconds > 0 {
                confirmed = confirmedSeconds / seconds
            }
            return YearReviewStats.Mode(
                id: id,
                label: label,
                symbol: symbol,
                meters: meters,
                seconds: seconds,
                confirmedFraction: min(max(confirmed, 0), 1)
            )
        }
    }

    // MARK: Rhythm

    /// Hours and weekdays of the trips whose way of travel is known. Nil when they are too
    /// small a part of the year's ground time, or too few hours, to say anything.
    private static func rhythm(
        analysis: YearReviewAnalysis,
        groundSeconds: TimeInterval
    ) -> YearReviewStats.Rhythm? {
        let calendar = analysis.calendar
        var hours = Array(repeating: 0.0, count: 24)
        var weekdays = Array(repeating: 0.0, count: 7)
        var identifiedSeconds: TimeInterval = 0
        var calendars: [TimeZone: Calendar] = [:]

        for item in analysis.ground {
            guard case .mode = item.fate else { continue }
            let part = item.part
            let seconds = max(part.duration, 0)
            guard seconds > 0 else { continue }
            identifiedSeconds += seconds

            // Hours on the clock where the trip began; the weekday of the day it is filed on.
            let zone = part.timeZone ?? calendar.timeZone
            let local: Calendar
            if let cached = calendars[zone] {
                local = cached
            } else {
                local = PlaceClock.calendar(calendar, in: zone)
                calendars[zone] = local
            }
            let record = InsightsMoveRecord(
                startDate: part.start,
                endDate: part.end,
                duration: seconds,
                distanceMeters: max(part.meters, 0),
                mode: part.mode,
                timeZone: zone
            )
            InsightsSnapshotBuilder.add(record, toHours: &hours, calendar: local)
            let weekday = calendar.component(.weekday, from: part.dayStart) - 1
            if weekdays.indices.contains(weekday) { weekdays[weekday] += seconds }
        }

        guard groundSeconds > 0 else { return nil }
        let coverage = min(identifiedSeconds / groundSeconds, 1)
        guard coverage >= YearReviewRules.minimumRhythmCoverage,
              identifiedSeconds >= YearReviewTuning.minimumRhythmSeconds else { return nil }
        let hourTotal = hours.reduce(0, +)
        let weekdayTotal = weekdays.reduce(0, +)
        guard hourTotal > 0, weekdayTotal > 0 else { return nil }

        return YearReviewStats.Rhythm(
            hourShares: hours.map { $0 / hourTotal },
            weekdayShares: weekdays.map { $0 / weekdayTotal },
            busiestHour: index(ofLargest: hours),
            busiestWeekday: index(ofLargest: weekdays),
            quietestWeekday: index(ofSmallest: weekdays),
            coverage: coverage
        )
    }

    private static func index(ofLargest values: [Double]) -> Int {
        var best = 0
        for index in values.indices where values[index] > values[best] { best = index }
        return best
    }

    private static func index(ofSmallest values: [Double]) -> Int {
        var best = 0
        for index in values.indices where values[index] < values[best] { best = index }
        return best
    }

    // MARK: Steps

    /// Steps of the year. Insights shows Apple Health's daily totals; when the caller
    /// passes those in (`YearReviewSource.healthSteps`) they are used. Otherwise this is
    /// the sum of the step counts stored on the year's trips, with the walking and running
    /// distance of the trips that have one.
    private static func steps(source: YearReviewSource, analysis: YearReviewAnalysis) -> YearReviewStats.Steps? {
        let calendar = analysis.calendar
        let yearStart = calendar.date(from: DateComponents(year: analysis.year, month: 1, day: 1))
        func since(_ firstDay: Date?) -> Date? {
            guard let firstDay, let yearStart else { return nil }
            return calendar.startOfDay(for: firstDay) > yearStart ? firstDay : nil
        }

        if let health = source.healthSteps, health.count > 0 {
            return YearReviewStats.Steps(
                count: health.count,
                walkingMeters: max(health.walkingMeters, 0),
                since: since(health.firstDay)
            )
        }

        var wholeTrip: [UUID: Int] = [:]
        var byPart: [UUID: Int] = [:]
        var walkingMeters = 0.0
        var firstDay: Date?
        for part in analysis.yearParts {
            let whole = part.moveStepCount ?? 0
            let own = part.stepCount ?? 0
            guard whole > 0 || own > 0 else { continue }
            if whole > 0 {
                wholeTrip[part.moveID] = whole
            } else {
                byPart[part.moveID, default: 0] += own
            }
            if part.mode == .walking || part.mode == .running {
                walkingMeters += max(part.meters, 0)
            }
            if let known = firstDay {
                firstDay = min(known, part.dayStart)
            } else {
                firstDay = part.dayStart
            }
        }
        var count = wholeTrip.values.reduce(0, +)
        for (moveID, steps) in byPart where wholeTrip[moveID] == nil {
            count += steps
        }
        guard count > 0 else { return nil }
        return YearReviewStats.Steps(count: count, walkingMeters: walkingMeters, since: since(firstDay))
    }
}
