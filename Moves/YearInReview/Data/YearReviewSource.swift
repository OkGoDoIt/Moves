import CoreLocation
import Foundation

/// Everything the year in review reads from the timeline, as plain values: the trips and
/// stays of one year and of the year before it (for the deltas).
///
/// `YearReviewSourceLoader` fills it from the store; tests build it by hand. Nothing in
/// here is a SwiftData row, so the stats and the questions are worked out from it on any
/// thread, any number of times, while the person answers.
struct YearReviewSource: Equatable, Sendable {
    var year: Int
    /// One entry per way a trip was taken (`MoveSegment.modeBreakdown`), for both years.
    var parts: [Part]
    /// Stays of both years, in any order.
    var stays: [Stay]
    /// Home and Work circles. A photo inside one is never offered.
    var privacyZones: [PrivacyZone]
    /// Steps from Apple Health for the year, when the caller has them. They win over the
    /// step counts stored on trips, which only cover trips taken on foot.
    var healthSteps: HealthSteps?
    /// Whether flights the timeline has no trip for may be worked out from the stays. Off
    /// when the person told Moves never to recognize flights by itself.
    var infersFlights = true
    /// The calendar every `dayStart` below was made on, and the one months, weekdays and
    /// the year's edges are read on. The phone's calendar when loaded from the store.
    var calendar: Calendar

    init(
        year: Int,
        parts: [Part] = [],
        stays: [Stay] = [],
        privacyZones: [PrivacyZone] = [],
        healthSteps: HealthSteps? = nil,
        calendar: Calendar = .current
    ) {
        self.year = year
        self.parts = parts
        self.stays = stays
        self.privacyZones = privacyZones
        self.healthSteps = healthSteps
        self.calendar = calendar
    }

    /// One stretch of a trip taken one way.
    struct Part: Equatable, Sendable, Identifiable {
        var moveID: UUID
        /// Position in the trip's `modeBreakdown`; 0 for a trip in one mode.
        var partIndex: Int
        /// The date of the day the trip is filed on (the day where it happened), as
        /// midnight of that date on the source's calendar: `DayTimeline.calendarDate(in:)`.
        var dayStart: Date
        var start: Date
        var end: Date
        /// Seconds moving, as Insights counts them.
        var duration: TimeInterval
        var meters: Double
        /// `TransportMode` raw value.
        var modeRaw: String
        /// `TransportModeSource` raw value of the trip.
        var modeSourceRaw: String
        /// `TimelineItemOrigin` raw value of the trip.
        var originRaw: String
        /// `ReviewState` raw value of the trip.
        var reviewStateRaw: String
        /// The person chose this part's mode.
        var isCorrected: Bool
        /// The trip's path came from a Health workout. The loader leaves this false:
        /// `MoveSegment.usesHealthWorkoutRoute` reads every fix of the trip, which for a
        /// year is the whole sample table. It only feeds `isConfirmed`, and a workout
        /// always has a known mode, so the cost is a lower `confirmedFraction`, no number.
        var hasHealthWorkout: Bool
        /// Steps of this part, when the part carries its own count.
        var stepCount: Int?
        /// Steps of the whole trip; the same on each of its parts.
        var moveStepCount: Int?
        /// Where the trip left from and arrived, when it has those stops.
        var startLatitude: Double?
        var startLongitude: Double?
        var startName: String?
        var startCityName: String?
        var startCountryCode: String?
        var endLatitude: Double?
        var endLongitude: Double?
        var endName: String?
        var endCityName: String?
        var endCountryCode: String?
        /// The clock hours are read on: the stop the trip left from, else the day's first
        /// stay. Nil reads on the source's calendar.
        var timeZone: TimeZone?

        var id: String { "\(moveID.uuidString)-\(partIndex)" }

        init(
            moveID: UUID = UUID(),
            partIndex: Int = 0,
            dayStart: Date,
            start: Date,
            end: Date,
            duration: TimeInterval? = nil,
            meters: Double,
            modeRaw: String,
            modeSourceRaw: String = TransportModeSource.auto.rawValue,
            originRaw: String = TimelineItemOrigin.sensor.rawValue,
            reviewStateRaw: String = ReviewState.none.rawValue,
            isCorrected: Bool = false,
            hasHealthWorkout: Bool = false,
            stepCount: Int? = nil,
            moveStepCount: Int? = nil,
            startLatitude: Double? = nil,
            startLongitude: Double? = nil,
            startName: String? = nil,
            startCityName: String? = nil,
            startCountryCode: String? = nil,
            endLatitude: Double? = nil,
            endLongitude: Double? = nil,
            endName: String? = nil,
            endCityName: String? = nil,
            endCountryCode: String? = nil,
            timeZone: TimeZone? = nil
        ) {
            self.moveID = moveID
            self.partIndex = partIndex
            self.dayStart = dayStart
            self.start = start
            self.end = end
            self.duration = duration ?? max(end.timeIntervalSince(start), 0)
            self.meters = meters
            self.modeRaw = modeRaw
            self.modeSourceRaw = modeSourceRaw
            self.originRaw = originRaw
            self.reviewStateRaw = reviewStateRaw
            self.isCorrected = isCorrected
            self.hasHealthWorkout = hasHealthWorkout
            self.stepCount = stepCount
            self.moveStepCount = moveStepCount
            self.startLatitude = startLatitude
            self.startLongitude = startLongitude
            self.startName = startName
            self.startCityName = startCityName
            self.startCountryCode = startCountryCode
            self.endLatitude = endLatitude
            self.endLongitude = endLongitude
            self.endName = endName
            self.endCityName = endCityName
            self.endCountryCode = endCountryCode
            self.timeZone = timeZone
        }
    }

    /// One stay.
    struct Stay: Equatable, Sendable, Identifiable {
        var id: UUID
        /// The date of the day the stay is filed on, as midnight on the source's calendar.
        var dayStart: Date
        var arrival: Date
        var departure: Date?
        var latitude: Double?
        var longitude: Double?
        var name: String?
        /// The geocode fields Insights reads; the learned place's win over the stay's own.
        var countryCode: String?
        var locality: String?
        var administrativeArea: String?
        /// `KnownPlaceCategory` raw value of the learned place ("home", "work"...).
        var categoryRaw: String?
        /// Photos attached to the stay, oldest first, capped by the loader.
        var photos: [Photo]

        init(
            id: UUID = UUID(),
            dayStart: Date,
            arrival: Date,
            departure: Date?,
            latitude: Double? = nil,
            longitude: Double? = nil,
            name: String? = nil,
            countryCode: String? = nil,
            locality: String? = nil,
            administrativeArea: String? = nil,
            categoryRaw: String? = nil,
            photos: [Photo] = []
        ) {
            self.id = id
            self.dayStart = dayStart
            self.arrival = arrival
            self.departure = departure
            self.latitude = latitude
            self.longitude = longitude
            self.name = name
            self.countryCode = countryCode
            self.locality = locality
            self.administrativeArea = administrativeArea
            self.categoryRaw = categoryRaw
            self.photos = photos
        }

        /// The record Insights resolves a country and city from, so both read a stay alike.
        var visitRecord: InsightsVisitRecord {
            var record = InsightsVisitRecord(countryCode: countryCode, locality: locality)
            record.administrativeArea = administrativeArea
            record.latitude = latitude
            record.longitude = longitude
            record.arrivalDate = arrival
            record.departureDate = departure
            return record
        }

        /// Home or Work: nothing from here is offered as a picture of the year.
        var isHomeOrWork: Bool {
            guard let category = KnownPlaceCategory(stored: categoryRaw) else { return false }
            return category == .home || category == .work
        }
    }

    struct Photo: Equatable, Sendable {
        /// `PHAsset` local identifier.
        var assetID: String
        var capturedAt: Date
        var latitude: Double?
        var longitude: Double?

        init(assetID: String, capturedAt: Date, latitude: Double? = nil, longitude: Double? = nil) {
            self.assetID = assetID
            self.capturedAt = capturedAt
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    struct HealthSteps: Equatable, Sendable {
        var count: Int
        var walkingMeters: Double
        /// First day Health has a count for, when that is known.
        var firstDay: Date?

        init(count: Int, walkingMeters: Double, firstDay: Date? = nil) {
            self.count = count
            self.walkingMeters = walkingMeters
            self.firstDay = firstDay
        }
    }
}

// MARK: - Reading a part

extension YearReviewSource.Part {
    var mode: TransportMode { TransportMode(rawValue: modeRaw) ?? .unknown }

    var isFlight: Bool { mode == .plane }

    /// The classifier gave up. Insights folds "stationary" trips into the same row.
    var isUnknownMode: Bool { mode == .unknown || mode == .stationary }

    /// Average speed in meters per second; 0 for a part with no duration.
    var speed: Double { duration > 0 ? max(meters, 0) / duration : 0 }

    /// The person, or a Health workout, vouches for this part's way of travel.
    var isConfirmed: Bool {
        modeSourceRaw == TransportModeSource.user.rawValue
            || reviewStateRaw == ReviewState.confirmed.rawValue
            || isCorrected
            || originRaw == TimelineItemOrigin.manual.rawValue
            || hasHealthWorkout
    }

    var startCoordinate: CLLocationCoordinate2D? {
        guard let startLatitude, let startLongitude else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: startLatitude, longitude: startLongitude)
        return PlaceTimeZone.isUsable(coordinate) ? coordinate : nil
    }

    var endCoordinate: CLLocationCoordinate2D? {
        guard let endLatitude, let endLongitude else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: endLatitude, longitude: endLongitude)
        return PlaceTimeZone.isUsable(coordinate) ? coordinate : nil
    }
}
