import BackgroundTasks
import CoreLocation
import CryptoKit
import Foundation
import OSLog
import SwiftData
import UIKit

struct ShareMapAggregateTrack {
    let id: UUID
    let transportMode: TransportMode
    let coordinates: [CLLocationCoordinate2D]
    /// Calendar day containing the move, used by the Map tab histogram and filters.
    let dayStart: Date
    let startDate: Date
    let endDate: Date
    let distanceMeters: CLLocationDistance

    init(
        id: UUID,
        transportMode: TransportMode,
        coordinates: [CLLocationCoordinate2D],
        dayStart: Date = .distantPast,
        startDate: Date = .distantPast,
        endDate: Date = .distantPast,
        distanceMeters: CLLocationDistance = 0
    ) {
        self.id = id
        self.transportMode = transportMode
        self.coordinates = coordinates
        self.dayStart = dayStart
        self.startDate = startDate
        self.endDate = endDate
        self.distanceMeters = distanceMeters
    }
}

@Model
final class ShareMapAggregate {
    var periodKey: String = ""
    var periodRawValue: String = ""
    var periodStart: Date = Date.now
    var sourceSignature: String = ""
    var generatedAt: Date = Date.now

    @Attribute(.externalStorage)
    var tracksData: Data? = nil

    init(
        periodKey: String,
        period: MovesSharePeriod,
        periodStart: Date,
        sourceSignature: String,
        tracksData: Data
    ) {
        self.periodKey = periodKey
        self.periodRawValue = period.rawValue
        self.periodStart = periodStart
        self.sourceSignature = sourceSignature
        self.generatedAt = .now
        self.tracksData = tracksData
    }
}

enum ShareMapAggregateStore {
    private struct StoredTrack: Codable {
        let id: UUID
        let transportModeRawValue: String
        let coordinatesData: Data
        let dayStart: Date?
        let startDate: Date?
        let endDate: Date?
        let distanceMeters: Double?

        enum CodingKeys: String, CodingKey {
            case id
            case transportModeRawValue
            case coordinatesData
            case dayStart
            case startDate
            case endDate
            case distanceMeters
        }

        init(
            id: UUID,
            transportModeRawValue: String,
            coordinatesData: Data,
            dayStart: Date?,
            startDate: Date?,
            endDate: Date?,
            distanceMeters: Double?
        ) {
            self.id = id
            self.transportModeRawValue = transportModeRawValue
            self.coordinatesData = coordinatesData
            self.dayStart = dayStart
            self.startDate = startDate
            self.endDate = endDate
            self.distanceMeters = distanceMeters
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            transportModeRawValue = try container.decode(String.self, forKey: .transportModeRawValue)
            coordinatesData = try container.decode(Data.self, forKey: .coordinatesData)
            dayStart = try container.decodeIfPresent(Date.self, forKey: .dayStart)
            startDate = try container.decodeIfPresent(Date.self, forKey: .startDate)
            endDate = try container.decodeIfPresent(Date.self, forKey: .endDate)
            distanceMeters = try container.decodeIfPresent(Double.self, forKey: .distanceMeters)
        }
    }

    static func supports(_ period: MovesSharePeriod) -> Bool {
        period == .month || period == .year
    }

    static func periodKey(
        for period: MovesSharePeriod,
        date: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String? {
        guard supports(period) else { return nil }
        let components = calendar.dateComponents([.year, .month], from: date)
        guard let year = components.year else { return nil }
        if period == .year {
            return "year:" + String(year)
        }
        guard let month = components.month else { return nil }
        return String(format: "month:%04d-%02d", year, month)
    }

    /// The fields of one move or place that decide whether a stored aggregate still holds.
    struct SourceRow: Sendable {
        let id: String
        let dayStart: Date
        let text: String
    }

    static func moveRow(_ move: MoveSegment, dayStart: Date) -> SourceRow {
        let storedRouteBytes = (move.manualRouteCoordinatesData?.count ?? 0)
            + (move.routeCacheCoordinatesData?.count ?? 0)
        let id = move.id.uuidString
        return SourceRow(
            id: id,
            dayStart: dayStart,
            text: [
                id,
                move.transportModeRawValue,
                String(move.startDate.timeIntervalSinceReferenceDate),
                String(move.endDate.timeIntervalSinceReferenceDate),
                String(Int(move.distanceMeters.rounded())),
                move.routeCacheSignature ?? "",
                String(storedRouteBytes)
            ].joined(separator: ":")
        )
    }

    static func placeRow(_ place: VisitPlace, dayStart: Date) -> SourceRow {
        let id = place.id.uuidString
        return SourceRow(
            id: id,
            dayStart: dayStart,
            text: [
                id,
                String(place.arrivalDate.timeIntervalSinceReferenceDate),
                String(place.departureDate?.timeIntervalSinceReferenceDate ?? 0),
                String(Int((place.latitude * 100_000).rounded())),
                String(Int((place.longitude * 100_000).rounded()))
            ].joined(separator: ":")
        )
    }

    static func sourceSignature(for timelines: [DayTimeline]) -> String {
        sourceSignature(
            moves: timelines.flatMap { day in day.moves.map { moveRow($0, dayStart: day.calendarDate()) } },
            places: timelines.flatMap { day in day.places.map { placeRow($0, dayStart: day.calendarDate()) } }
        )
    }

    static func sourceSignature(moves: [SourceRow], places: [SourceRow]) -> String {
        let source = [moves, places]
            .map { rows in rows.sorted { $0.id < $1.id }.map(\.text).joined(separator: ",") }
            .joined(separator: "|")
        let digest = SHA256.hash(data: Data(source.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        // Tracks are drawn from `MoveRouteGeometry.rawCoordinates`, so a new fix rule rebuilds them.
        return "tracks-v4:\(RouteFixAccuracy.ruleVersion):" + digest
    }

    static func cachedTracks(
        for period: MovesSharePeriod,
        periodStart: Date,
        timelines: [DayTimeline],
        in context: ModelContext
    ) -> [ShareMapAggregateTrack]? {
        guard let key = periodKey(for: period, date: periodStart) else { return nil }
        var descriptor = FetchDescriptor<ShareMapAggregate>(
            predicate: #Predicate { $0.periodKey == key },
            sortBy: [SortDescriptor(\.generatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        guard let aggregate = try? context.fetch(descriptor).first,
              aggregate.sourceSignature == sourceSignature(for: timelines),
              let data = aggregate.tracksData else {
            return nil
        }
        return decodeTracks(data)
    }

    static func encodeTracks(_ tracks: [ShareMapAggregateTrack]) throws -> Data {
        let stored = tracks.map {
            StoredTrack(
                id: $0.id,
                transportModeRawValue: $0.transportMode.rawValue,
                coordinatesData: RouteCoordinateStorage.encode($0.coordinates) ?? Data(),
                dayStart: $0.dayStart,
                startDate: $0.startDate,
                endDate: $0.endDate,
                distanceMeters: $0.distanceMeters
            )
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(stored)
    }

    private static func decodeTracks(_ data: Data) -> [ShareMapAggregateTrack]? {
        guard let stored = try? PropertyListDecoder().decode([StoredTrack].self, from: data) else {
            return nil
        }
        return stored.compactMap { track in
            let coordinates = RouteCoordinateStorage.decode(track.coordinatesData)
            guard coordinates.count > 1 else { return nil }
            return ShareMapAggregateTrack(
                id: track.id,
                transportMode: TransportMode(rawValue: track.transportModeRawValue) ?? .unknown,
                coordinates: coordinates,
                dayStart: track.dayStart ?? .distantPast,
                startDate: track.startDate ?? .distantPast,
                endDate: track.endDate ?? .distantPast,
                distanceMeters: track.distanceMeters ?? 0
            )
        }
    }
}

enum ShareMapAggregateBuilder {
    private static let log = Logger(subsystem: MovesAppIdentity.bundleIdentifier, category: "ShareMapAggregate")

    /// Reads the store into plain values before doing any work with them.
    ///
    /// This runs on its own context while the reconciler, CloudKit, and the person's
    /// edits delete rows on others. Touching a model whose row has gone aborts the
    /// process with nothing to catch, so nothing here walks a relationship lazily:
    /// each fetch names what it needs up front and is copied out at once.
    private struct Source {
        var moves: [ShareMapAggregateStore.SourceRow]
        var places: [ShareMapAggregateStore.SourceRow]

        /// A row is grouped by the day it is filed on, which can sit a day off its start
        /// on the phone's clock; a week of margin keeps every row of `interval` in.
        static let filingMargin: TimeInterval = 7 * 24 * 60 * 60

        /// - Parameter interval: Only trips starting and stays arriving around it; nil
        ///   reads the whole history. Callers still group rows by the day they are filed on.
        init(in context: ModelContext, around interval: DateInterval? = nil) throws {
            var moveFetch = FetchDescriptor<MoveSegment>.live()
            var placeFetch = FetchDescriptor<VisitPlace>.live()
            if let interval {
                let start = interval.start.addingTimeInterval(-Self.filingMargin)
                let end = interval.end.addingTimeInterval(Self.filingMargin)
                moveFetch.predicate = #Predicate {
                    $0.dayTimeline != nil && $0.startDate >= start && $0.startDate < end
                }
                placeFetch.predicate = #Predicate {
                    $0.dayTimeline != nil && $0.arrivalDate >= start && $0.arrivalDate < end
                }
            }
            moveFetch.relationshipKeyPathsForPrefetching = [\.dayTimeline]
            moves = try context.fetch(moveFetch).compactMap { move in
                // Months and years group days by their own date on the phone's calendar.
                move.dayTimeline.map { ShareMapAggregateStore.moveRow(move, dayStart: $0.calendarDate()) }
            }
            placeFetch.relationshipKeyPathsForPrefetching = [\.dayTimeline]
            places = try context.fetch(placeFetch).compactMap { place in
                place.dayTimeline.map { ShareMapAggregateStore.placeRow(place, dayStart: $0.calendarDate()) }
            }
        }
    }

    static func refreshAll(in modelContainer: ModelContainer) async {
        await TimelineSchemaUpgrader.waitUntilFinished()
        let work = Task.detached(priority: .utility) {
            do {
                try Task.checkCancellation()
                let context = ModelContext(modelContainer)
                let source = try Source(in: context)
                for period in [MovesSharePeriod.month, .year] {
                    let moves = Dictionary(grouping: source.moves) { period.start(for: $0.dayStart) }
                    let places = Dictionary(grouping: source.places) { period.start(for: $0.dayStart) }
                    for periodStart in Set(moves.keys).union(places.keys).sorted() {
                        try Task.checkCancellation()
                        try rebuildIfNeeded(
                            moves: moves[periodStart] ?? [],
                            places: places[periodStart] ?? [],
                            period: period,
                            periodStart: periodStart,
                            in: context
                        )
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                log.error("Could not refresh map aggregates: \(error.localizedDescription, privacy: .public)")
            }
        }
        await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
    }

    /// Least time between two foreground refreshes of the current month and year.
    static let recentRefreshInterval: TimeInterval = 30 * 60
    @MainActor private static var lastRecentRefreshAt: Date?

    /// Prepares the current month and year while plugged in, at most every half hour.
    ///
    /// Opening the app used to refresh every period of the whole history: build 82 read
    /// twelve years of trips and stays and rebuilt this year's 1,157 tracks on every open,
    /// 9.7 s on average. Only the newest periods change from day to day. The background task
    /// still checks everything (`refreshAll`), and the Map and Share screens rebuild a stale
    /// period they open.
    @MainActor
    static func refreshRecent(in modelContainer: ModelContainer, now: Date = .now) async {
        await TimelineSchemaUpgrader.waitUntilFinished()
        let batteryState = UIDevice.current.batteryState
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled, batteryState == .charging || batteryState == .full else { return }
        if let last = lastRecentRefreshAt, now.timeIntervalSince(last) < recentRefreshInterval, now >= last {
            return
        }
        lastRecentRefreshAt = now
        await refreshRecentPeriods(in: modelContainer, now: now)
    }

    /// The current month and year, from that year's trips and stays only.
    static func refreshRecentPeriods(in modelContainer: ModelContainer, now: Date = .now) async {
        let work = Task.detached(priority: .utility) {
            do {
                guard let year = MovesSharePeriod.year.dateInterval(containing: now) else { return }
                let context = ModelContext(modelContainer)
                let source = try Source(in: context, around: year)
                for period in [MovesSharePeriod.month, .year] {
                    try Task.checkCancellation()
                    let periodStart = period.start(for: now)
                    try rebuildIfNeeded(
                        moves: source.moves.filter { period.contains($0.dayStart, periodStart: periodStart) },
                        places: source.places.filter { period.contains($0.dayStart, periodStart: periodStart) },
                        period: period,
                        periodStart: periodStart,
                        in: context
                    )
                }
            } catch is CancellationError {
                return
            } catch {
                log.error("Could not refresh recent map aggregates: \(error.localizedDescription, privacy: .public)")
            }
        }
        await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
    }

    static func refresh(
        period: MovesSharePeriod,
        periodStart: Date,
        in modelContainer: ModelContainer
    ) async {
        guard ShareMapAggregateStore.supports(period) else { return }
        let work = Task.detached(priority: .userInitiated) {
            do {
                try Task.checkCancellation()
                let context = ModelContext(modelContainer)
                let source = try Source(in: context, around: period.dateInterval(containing: periodStart))
                try rebuildIfNeeded(
                    moves: source.moves.filter { period.contains($0.dayStart, periodStart: periodStart) },
                    places: source.places.filter { period.contains($0.dayStart, periodStart: periodStart) },
                    period: period,
                    periodStart: period.start(for: periodStart),
                    in: context
                )
            } catch is CancellationError {
                return
            } catch {
                log.error("Could not refresh requested map aggregate: \(error.localizedDescription, privacy: .public)")
            }
        }
        await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
    }

    private static func rebuildIfNeeded(
        moves: [ShareMapAggregateStore.SourceRow],
        places: [ShareMapAggregateStore.SourceRow],
        period: MovesSharePeriod,
        periodStart: Date,
        in context: ModelContext
    ) throws {
        guard !moves.isEmpty || !places.isEmpty,
              let key = ShareMapAggregateStore.periodKey(for: period, date: periodStart) else { return }
        let signature = ShareMapAggregateStore.sourceSignature(moves: moves, places: places)
        let descriptor = FetchDescriptor<ShareMapAggregate>(
            predicate: #Predicate { $0.periodKey == key },
            sortBy: [SortDescriptor(\.generatedAt, order: .reverse)]
        )
        let existing = try context.fetch(descriptor)
        if existing.first?.sourceSignature == signature, existing.first?.tracksData != nil {
            return
        }

        let tracks = try tracks(for: period, periodStart: periodStart, in: context)
        try Task.checkCancellation()
        let data = try ShareMapAggregateStore.encodeTracks(tracks)

        let aggregate: ShareMapAggregate
        if let current = existing.first {
            aggregate = current
            aggregate.periodRawValue = period.rawValue
            aggregate.periodStart = periodStart
            aggregate.sourceSignature = signature
            aggregate.generatedAt = .now
            aggregate.tracksData = data
        } else {
            aggregate = ShareMapAggregate(
                periodKey: key,
                period: period,
                periodStart: periodStart,
                sourceSignature: signature,
                tracksData: data
            )
            context.insert(aggregate)
        }
        for duplicate in existing.dropFirst() {
            context.delete(duplicate)
        }
        try context.save()
        log.info("Stored \(tracks.count) tracks for \(key, privacy: .public)")
    }

    private static func tracks(
        for period: MovesSharePeriod,
        periodStart: Date,
        in context: ModelContext
    ) throws -> [ShareMapAggregateTrack] {
        guard let interval = period.dateInterval(containing: periodStart) else { return [] }
        // A move belongs to the day it started on, but editing its times can leave it
        // a little way outside. Read a day either side and keep what the day says.
        let lowerBound = interval.start.addingTimeInterval(-24 * 60 * 60)
        let upperBound = interval.end.addingTimeInterval(24 * 60 * 60)
        var fetch = FetchDescriptor<MoveSegment>(
            predicate: #Predicate { $0.startDate >= lowerBound && $0.startDate < upperBound && $0.dayTimeline != nil },
            sortBy: [SortDescriptor(\.startDate)]
        )
        fetch.relationshipKeyPathsForPrefetching = [\.dayTimeline, \.startPlace, \.endPlace, \.samplesStorage]

        let maximumCoordinateCount = period == .year ? 80 : 120
        return try context.fetch(fetch).compactMap { move -> ShareMapAggregateTrack? in
            guard !Task.isCancelled,
                  let dayStart = move.dayTimeline?.calendarDate(),
                  period.contains(dayStart, periodStart: periodStart) else { return nil }
            let fallback = MoveRouteGeometry.rawCoordinates(for: move)
            let routeSignature = MoveRouteGeometry.cacheSignature(for: move, fallback: fallback)
            let coordinates = move.manualRouteCoordinates
                ?? move.cachedRouteCoordinates(for: routeSignature)
                ?? fallback
            guard coordinates.count > 1 else { return nil }
            return ShareMapAggregateTrack(
                id: move.id,
                transportMode: move.transportMode,
                coordinates: downsampled(coordinates, maximumCount: maximumCoordinateCount),
                dayStart: dayStart,
                startDate: move.startDate,
                endDate: move.endDate,
                distanceMeters: move.distanceMeters
            )
        }
    }

    private static func downsampled(
        _ coordinates: [CLLocationCoordinate2D],
        maximumCount: Int
    ) -> [CLLocationCoordinate2D] {
        guard coordinates.count > maximumCount, maximumCount > 1 else { return coordinates }
        let step = Double(coordinates.count - 1) / Double(maximumCount - 1)
        return (0..<maximumCount).map { index in
            coordinates[min(Int((Double(index) * step).rounded()), coordinates.count - 1)]
        }
    }
}

enum ShareMapAggregateBackgroundTask {
    /// Must stay in sync with `BGTaskSchedulerPermittedIdentifiers` in `Info.plist`,
    /// which declares it as `$(PRODUCT_BUNDLE_IDENTIFIER).shareMapAggregates`.
    static let taskIdentifier = "\(MovesAppIdentity.bundleIdentifier).shareMapAggregates"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            handle(task as! BGProcessingTask)
        }
    }

    @discardableResult
    static func scheduleNextRun(now: Date = .now) -> Task<Void, Never> {
        BackgroundProcessingSchedule(
            identifier: taskIdentifier,
            earliestBeginDate: now.addingTimeInterval(6 * 60 * 60),
            requiresExternalPower: true
        ).ensureScheduled()
    }

    private static func handle(_ task: BGProcessingTask) {
        let work = Task {
            await scheduleNextRun().value
            if ProcessInfo.processInfo.isLowPowerModeEnabled {
                task.setTaskCompleted(success: !Task.isCancelled)
                return
            }
            do {
                let container = try await MainActor.run { try MovesApp.sharedContainer() }
                await ShareMapAggregateBuilder.refreshAll(in: container)
                task.setTaskCompleted(success: !Task.isCancelled)
            } catch {
                task.setTaskCompleted(success: false)
            }
        }
        task.expirationHandler = { work.cancel() }
    }
}
