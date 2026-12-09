import Foundation
import os
import SwiftData
import WidgetKit
#if canImport(CoreLocation)
import CoreLocation
#endif
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

extension TimelineWidgetSnapshotStore {
    private static let encoder = JSONEncoder()

    static func save(_ snapshot: TimelineWidgetSnapshot) {
        // Most saves to the timeline leave today's numbers and route as they were. Writing
        // those again reloaded every widget and sent the watch a new copy each time.
        let stored = MovesWidgetSharedStore.userDefaults.data(forKey: MovesWidgetSharedStore.snapshotKey)
        let isUnchanged = stored
            .flatMap { try? JSONDecoder().decode(TimelineWidgetSnapshot.self, from: $0) }?
            .hasSameContent(as: snapshot) ?? false
        if !isUnchanged {
            guard let data = try? encoder.encode(snapshot) else { return }
            MovesWidgetSharedStore.userDefaults.set(data, forKey: MovesWidgetSharedStore.snapshotKey)
            WidgetCenter.shared.reloadAllTimelines()
            #if os(iOS)
            TimelineWidgetSnapshotPhoneRelay.sendToWatch(data)
            #endif
            return
        }
        #if os(iOS)
        // The same day again, but the watch missed it when it was new.
        if let stored, TimelineWidgetSnapshotPhoneRelay.owesWatch {
            TimelineWidgetSnapshotPhoneRelay.sendToWatch(stored)
        }
        #endif
    }
}

#if os(iOS)
enum TimelineWidgetSnapshotPhoneRelay {
    private static let owed = OSAllocatedUnfairLock(initialState: false)

    /// True when the newest snapshot could not be handed over because the link to the
    /// watch was not up yet.
    static var owesWatch: Bool { owed.withLock { $0 } }

    static func sendToWatch(_ data: Data) {
        guard WCSession.isSupported() else { return }

        let session = WCSession.default
        guard session.activationState == .activated else {
            owed.withLock { $0 = true }
            return
        }
        owed.withLock { $0 = false }
        guard session.isPaired, session.isWatchAppInstalled else { return }

        try? session.updateApplicationContext([
            MovesWidgetSharedStore.snapshotKey: data
        ])
    }
}
#endif

/// Publishes today's snapshot for the widgets and the watch.
///
/// Built on a context of its own from one fetch of today's rows, never from rows a view
/// holds: the rebuild retires trips and stops on another context while the timeline is
/// on screen. A newer request replaces one still running.
enum TimelineWidgetSnapshotPublisher {
    @MainActor private static var running: Task<Void, Never>?

    @MainActor
    static func publishToday(from container: ModelContainer, now: Date = .now) {
        running?.cancel()
        let key = DayTimeline.makeDayKey(for: now)
        running = Task.detached(priority: .utility) {
            guard let snapshot = snapshot(forDayKey: key, in: ModelContext(container)), !Task.isCancelled else { return }
            TimelineWidgetSnapshotStore.save(snapshot)
        }
    }

    /// Publishes today's snapshot and returns once it is saved, for callers iOS may suspend
    /// as soon as they finish. Capture calls this after each stay rebuild, which is when
    /// today's stops and trips change while no view is on screen.
    static func publishTodayAndWait(from container: ModelContainer, now: Date = .now) async {
        let key = DayTimeline.makeDayKey(for: now)
        await Task.detached(priority: .utility) {
            guard let snapshot = snapshot(forDayKey: key, in: ModelContext(container)) else { return }
            TimelineWidgetSnapshotStore.save(snapshot)
        }.value
    }

    /// Today's snapshot read on `context`, or nil when the day has no row yet.
    static func snapshot(forDayKey key: String, in context: ModelContext) -> TimelineWidgetSnapshot? {
        // The day's trips and their fixes come in with the fetch, so building the snapshot
        // reads rows already in memory instead of faulting them in one by one.
        var moves = FetchDescriptor<MoveSegment>(predicate: #Predicate { $0.dayTimeline?.dayKey == key })
        moves.relationshipKeyPathsForPrefetching = [\.samplesStorage]
        _ = try? context.fetch(moves)
        var query = FetchDescriptor<DayTimeline>(predicate: #Predicate { $0.dayKey == key })
        query.fetchLimit = 1
        query.relationshipKeyPathsForPrefetching = [\.movesStorage, \.placesStorage]
        guard let day = try? context.fetch(query).first else { return nil }
        return TimelineWidgetSnapshot.make(from: day)
    }
}

extension TimelineWidgetSnapshot {
    /// Whether the widgets would draw `other` exactly as they draw this one.
    func hasSameContent(as other: TimelineWidgetSnapshot) -> Bool {
        dayKey == other.dayKey
            && dayTitle == other.dayTitle
            && totalDistanceMeters == other.totalDistanceMeters
            && visitedLocationCount == other.visitedLocationCount
            && moveCount == other.moveCount
            && transportMetrics == other.transportMetrics
            && routePoints == other.routePoints
    }

    static func make(from dayTimeline: DayTimeline) -> TimelineWidgetSnapshot {
        var distanceByMode: [TransportMode: Double] = [:]

        for part in dayTimeline.moves.flatMap(\.modeBreakdown) {
            let aggregatedMode = aggregatedDisplayMode(for: part.mode)
            distanceByMode[aggregatedMode, default: 0] += max(part.distanceMeters, 0)
        }

        let metrics = distanceByMode
            .map { mode, distance in
                TimelineWidgetTransportMetric(
                    id: mode.rawValue,
                    title: mode.title,
                    symbolName: mode.symbolName,
                    colorAssetName: MovesPalette.transportColorAssetName(for: mode),
                    distanceMeters: distance
                )
            }
            .sorted {
                if $0.distanceMeters != $1.distanceMeters {
                    return $0.distanceMeters > $1.distanceMeters
                }
                return $0.title < $1.title
            }

        let totalDistance = metrics.reduce(0) { $0 + $1.distanceMeters }
        let routePoints = compressedRoutePoints(for: dayTimeline, limit: 320)

        return TimelineWidgetSnapshot(
            generatedAt: .now,
            dayKey: dayTimeline.dayKey,
            dayTitle: dayTimeline.calendarDate().formatted(.dateTime.weekday(.wide).day().month(.abbreviated)),
            totalDistanceMeters: totalDistance,
            visitedLocationCount: dayTimeline.uniqueLocationCount,
            moveCount: dayTimeline.moves.count,
            transportMetrics: metrics,
            routePoints: routePoints
        )
    }

    private static func aggregatedDisplayMode(for mode: TransportMode) -> TransportMode {
        switch mode {
        case .walking, .running:
            return .walking
        default:
            return mode
        }
    }

    /// Downsamples each move so the widget canvas stays light, keeping mode color per vertex.
    private static func compressedRoutePoints(
        for dayTimeline: DayTimeline,
        limit: Int
    ) -> [TimelineWidgetRoutePoint] {
        let moves = dayTimeline.moves.sorted { $0.startDate < $1.startDate }
        var colored: [(color: String, coordinate: CLLocationCoordinate2D)] = []
        colored.reserveCapacity(limit)

        for move in moves {
            let color = MovesPalette.transportColorAssetName(for: move.transportMode)
            let fallback = MoveRouteGeometry.rawCoordinates(for: move)
            let signature = MoveRouteGeometry.cacheSignature(for: move, fallback: fallback)
            let coordinates = move.manualRouteCoordinates
                ?? move.cachedRouteCoordinates(for: signature)
                ?? fallback
            for coordinate in coordinates {
                colored.append((color, coordinate))
            }
        }

        guard !colored.isEmpty else { return [] }
        let stride = max(colored.count / max(limit, 1), 1)
        return colored.enumerated().compactMap { index, item in
            guard index.isMultiple(of: stride) || index == colored.count - 1 else { return nil }
            return TimelineWidgetRoutePoint(
                latitude: item.coordinate.latitude,
                longitude: item.coordinate.longitude,
                colorAssetName: item.color
            )
        }
    }
}
