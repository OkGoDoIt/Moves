import ActivityKit
import CoreLocation
import Foundation

@MainActor
final class RouteTrackingLiveActivityCoordinator {
    private var lastLocation: CLLocation?
    private var distanceMeters: CLLocationDistance = 0
    private var sampleCount = 0
    private var lastPublishedAt: ContinuousClock.Instant?
    private var trackingStartedAt: Date?
    private var colorAssetName = "MovesTransportWalking"
    private var symbolName = "figure.walk"

    func synchronize(startedAt: Date?, endsAt: Date?) async {
        guard let startedAt, let endsAt, endsAt > .now else {
            await end()
            return
        }

        let existing = Activity<MovesRouteTrackingAttributes>.activities.first
        if let existing,
           abs(existing.attributes.startedAt.timeIntervalSince(startedAt)) < 1 {
            if trackingStartedAt != startedAt {
                trackingStartedAt = startedAt
                distanceMeters = existing.content.state.distanceMeters
                sampleCount = existing.content.state.sampleCount
                colorAssetName = existing.content.state.colorAssetName
                symbolName = existing.content.state.symbolName
                lastPublishedAt = .now
            }
            if existing.content.state.endsAt != endsAt {
                await publish(on: existing, endsAt: endsAt)
            }
            return
        }

        for activity in Activity<MovesRouteTrackingAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let state = MovesRouteTrackingAttributes.ContentState(
            endsAt: endsAt,
            distanceMeters: 0,
            sampleCount: 0,
            lastUpdatedAt: .now,
            colorAssetName: colorAssetName,
            symbolName: symbolName
        )
        let content = ActivityContent(state: state, staleDate: endsAt)

        do {
            _ = try Activity.request(
                attributes: MovesRouteTrackingAttributes(startedAt: startedAt),
                content: content,
                pushType: nil,
                style: .standard
            )
            trackingStartedAt = startedAt
            lastPublishedAt = .now
        } catch {
            // Tracking remains functional if Live Activities are unavailable.
        }
    }

    func record(_ locations: [CLLocation], endsAt: Date?, mode: TransportMode? = nil) async {
        guard let endsAt, endsAt > .now, !locations.isEmpty else { return }

        for location in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            if let lastLocation {
                let segmentDistance = lastLocation.distance(from: location)
                if segmentDistance.isFinite, segmentDistance >= 0, segmentDistance < 5_000 {
                    distanceMeters += segmentDistance
                }
            }
            lastLocation = location
            sampleCount += 1
        }

        let now = ContinuousClock.now
        guard lastPublishedAt.map({ now - $0 >= .seconds(15) }) ?? true else { return }
        guard let activity = Activity<MovesRouteTrackingAttributes>.activities.first else { return }
        apply(mode ?? CoreMotionTransportClassifier.inferredMode(from: locations))
        await publish(on: activity, endsAt: endsAt)
    }

    func end() async {
        let finalState = Activity<MovesRouteTrackingAttributes>.activities.first.map {
            MovesRouteTrackingAttributes.ContentState(
                endsAt: min($0.content.state.endsAt, .now),
                distanceMeters: distanceMeters,
                sampleCount: sampleCount,
                lastUpdatedAt: .now,
                colorAssetName: colorAssetName,
                symbolName: symbolName
            )
        }
        let finalContent = finalState.map { ActivityContent(state: $0, staleDate: nil) }

        for activity in Activity<MovesRouteTrackingAttributes>.activities {
            await activity.end(finalContent, dismissalPolicy: .default)
        }

        lastLocation = nil
        distanceMeters = 0
        sampleCount = 0
        lastPublishedAt = nil
        trackingStartedAt = nil
        colorAssetName = "MovesTransportWalking"
        symbolName = "figure.walk"
    }

    private func apply(_ mode: TransportMode) {
        let displayMode: TransportMode
        switch mode {
        case .stationary, .unknown:
            displayMode = .walking
        default:
            displayMode = mode
        }
        colorAssetName = MovesPalette.transportColorAssetName(for: displayMode)
        symbolName = displayMode.symbolName
    }

    private func publish(
        on activity: Activity<MovesRouteTrackingAttributes>,
        endsAt: Date
    ) async {
        let state = MovesRouteTrackingAttributes.ContentState(
            endsAt: endsAt,
            distanceMeters: distanceMeters,
            sampleCount: sampleCount,
            lastUpdatedAt: .now,
            colorAssetName: colorAssetName,
            symbolName: symbolName
        )
        lastPublishedAt = .now
        await activity.update(ActivityContent(state: state, staleDate: endsAt))
    }
}
