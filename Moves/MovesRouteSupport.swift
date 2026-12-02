//
//  MovesRouteSupport.swift
//  Raul
//
//  Shared route rendering helpers used by timeline and detail views.
//

import Foundation
import SwiftUI
import MapKit
import UIKit

enum MovesPalette {
    static let backgroundTop = Color(uiColor: .systemGroupedBackground)
    static let backgroundBottom = Color(uiColor: .secondarySystemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemBackground)
    static let border = Color(uiColor: .separator).opacity(0.45)
    static let rail = Color(uiColor: .separator).opacity(0.75)
    static let textFieldBackground = Color(uiColor: .tertiarySystemBackground)
    static let frostedFill = Color(uiColor: .tertiarySystemFill)
    static let place = Color("MovesPlace")
    static let move = Color("MovesMove")
    static let start = Color("MovesStart")
    static let routeTracking = Color("MovesRouteTracking")
    static let healthRoute = Color(uiColor: .systemPink)

    static func transport(_ mode: TransportMode) -> Color {
        Color(transportColorAssetName(for: mode))
    }

    static func transportColorAssetName(for mode: TransportMode) -> String {
        switch mode {
        case .walking:
            return "MovesTransportWalking"
        case .running:
            return "MovesTransportRunning"
        case .swimming:
            return "MovesTransportBoat"
        case .cycling:
            return "MovesTransportCycling"
        case .automotive:
            return "MovesTransportAutomotive"
        case .train:
            return "MovesTransportTrain"
        case .plane:
            return "MovesTransportPlane"
        case .boat:
            return "MovesTransportBoat"
        case .stationary, .unknown:
            return "MovesTransportUnknown"
        }
    }

    /// Lightens `base` as `fraction` goes from 0 (slow) to 1 (fast).
    static func speedShade(base: Color, fraction: Double) -> Color {
        let t = min(max(fraction, 0), 1)
        return base.mix(with: .white, by: t * 0.42)
    }
}

enum DurationFormatter {
    private static let formatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter
    }()

    static func text(for duration: TimeInterval) -> String {
        formatter.string(from: max(duration, 0)) ?? "0m"
    }

    /// One-line stay or chip duration. Sub-minute stays are `<1m`, not `0m`.
    static func compactText(for duration: TimeInterval) -> String {
        if duration < 60 {
            return String(localized: "<1m")
        }
        return text(for: duration)
    }
}

struct LiveRouteTrackingSnapshot {
    let startDate: Date
    let latestDate: Date
    let sampleCount: Int
    let distanceMeters: CLLocationDistance
    let coordinates: [CLLocationCoordinate2D]
    /// True for a trip everyday tracking is following; false for manual Route Tracking.
    var isFollowedTrip = false

    var id: String {
        [
            Int(startDate.timeIntervalSince1970.rounded()),
            Int(latestDate.timeIntervalSince1970.rounded()),
            sampleCount,
            Int(distanceMeters.rounded())
        ]
        .map(String.init)
        .joined(separator: "|")
    }

    var duration: TimeInterval {
        max(latestDate.timeIntervalSince(startDate), 0)
    }
}

struct RouteCoordinateStoragePoint: Codable, Hashable {
    let latitude: Double
    let longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum RouteCoordinateStorage {
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    static func encode(_ coordinates: [CLLocationCoordinate2D]) -> Data? {
        let payload = coordinates.map(RouteCoordinateStoragePoint.init)
        return try? encoder.encode(payload)
    }

    static func decode(_ data: Data?) -> [CLLocationCoordinate2D] {
        guard let data else { return [] }

        guard let payload = try? decoder.decode([RouteCoordinateStoragePoint].self, from: data) else {
            return []
        }

        return payload.map(\.coordinate)
    }
}

@MainActor
func liveRouteTrackingSnapshot(
    for dayTimeline: DayTimeline,
    captureManager: MovesLocationCaptureManager
) -> LiveRouteTrackingSnapshot? {
    let routeTrackingEndsAt = captureManager.temporaryRouteTrackingEndsAt.flatMap { $0 > .now ? $0 : nil }
    // A trip everyday tracking is following shows the same way, on today's page only.
    let followedSince = routeTrackingEndsAt == nil && Calendar.autoupdatingCurrent.isDateInToday(dayTimeline.dayStart)
        ? captureManager.followedTripStartedAt
        : nil
    guard routeTrackingEndsAt != nil || followedSince != nil else {
        return nil
    }
    let sessionStartedAt = routeTrackingEndsAt != nil
        ? captureManager.temporaryRouteTrackingStartedAt
        : followedSince

    let sortedSamples = dayTimeline.samples.sorted(by: { $0.timestamp < $1.timestamp })
    let preferredSamples = sortedSamples.preferredRouteDisplaySamples

    let liveSamples = liveRouteSessionSamples(
        from: preferredSamples,
        startedAt: sessionStartedAt
    )

    let startDate = sessionStartedAt
        ?? liveSamples.first?.timestamp
        ?? captureManager.lastCaptureAt
        ?? routeTrackingEndsAt
        ?? .now
    let latestDate = liveSamples.last?.timestamp ?? captureManager.lastCaptureAt ?? startDate
    let anchorCoordinate = liveRouteAnchorCoordinate(for: dayTimeline, startDate: startDate)

    // The line in progress follows the same accuracy rule as a finished trip, so one wild
    // fix does not spike it; the session's times still count every fix.
    var coordinates = liveSamples.filter(RouteFixAccuracy.isUsable).map(\.coordinate)
    if let anchorCoordinate {
        coordinates.insert(anchorCoordinate, at: 0)
    }

    coordinates = RouteCoordinateOps.dedupeSequentialCoordinates(
        coordinates,
        minimumDistanceMeters: 4
    )

    return LiveRouteTrackingSnapshot(
        startDate: startDate,
        latestDate: latestDate,
        sampleCount: liveSamples.count,
        distanceMeters: routeDistance(for: coordinates),
        coordinates: coordinates,
        isFollowedTrip: followedSince != nil
    )
}

func liveRouteSessionSamples(
    from preferredSamples: [LocationSample],
    startedAt: Date?
) -> [LocationSample] {
    guard !preferredSamples.isEmpty else { return [] }

    if let startedAt {
        return preferredSamples.filter { $0.timestamp >= startedAt }
    }

    guard let lastSample = preferredSamples.last else {
        return []
    }

    let maximumGap: TimeInterval = 90 * 60
    var sessionSamples: [LocationSample] = [lastSample]
    var previousSample = lastSample

    for sample in preferredSamples.dropLast().reversed() {
        let gap = previousSample.timestamp.timeIntervalSince(sample.timestamp)
        if gap > maximumGap {
            break
        }

        sessionSamples.insert(sample, at: 0)
        previousSample = sample
    }

    return sessionSamples
}

func liveRouteAnchorCoordinate(
    for dayTimeline: DayTimeline,
    startDate: Date
) -> CLLocationCoordinate2D? {
    let sortedPlaces = dayTimeline.places.sorted(by: { $0.arrivalDate < $1.arrivalDate })
    if let anchorPlace = sortedPlaces.last(where: { $0.arrivalDate <= startDate }) {
        return anchorPlace.coordinate
    }
    return sortedPlaces.last?.coordinate
}

func routeDistance(for coordinates: [CLLocationCoordinate2D]) -> CLLocationDistance {
    guard coordinates.count > 1 else { return 0 }

    return zip(coordinates, coordinates.dropFirst()).reduce(0) { partialResult, pair in
        partialResult + RouteCoordinateOps.distanceMeters(from: pair.0, to: pair.1)
    }
}

enum MapRegionFactory {
    /// Padding applied to the bounding box so markers are not clipped.
    private static let boundingBoxPadding = 1.5
    /// Floor used for a single point or identical start/end coordinates.
    private static let minimumDelta = 0.01
    /// MapKit rejects `latitudeDelta` above 180 in `MKMapSnapshotOptions.setRegion:`.
    private static let maximumLatitudeDelta = 180.0
    /// MapKit rejects `longitudeDelta` above 360 in `MKMapSnapshotOptions.setRegion:`.
    private static let maximumLongitudeDelta = 360.0

    /// Camera used when a day has no usable coordinates (Apple Park).
    static let fallbackRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 37.3349, longitude: -122.0090),
        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
    )

    /// Region that fits `coordinates`, always safe to assign to MapKit snapshotters and cameras.
    ///
    /// Empty days, a single point, identical start/end, NaN/Inf, and latitudes
    /// outside ±90 are filtered or clamped. `MKMapSnapshotOptions.setRegion:`
    /// raises an uncaught `NSException` (SIGABRT) for those degenerate regions;
    /// Swift `do/catch` cannot swallow it.
    static func region(for coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let usable = coordinates.filter(isUsableCoordinate)
        guard let first = usable.first else {
            return fallbackRegion
        }

        var minLat = first.latitude
        var maxLat = first.latitude

        for coordinate in usable.dropFirst() {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
        }

        // Longitude wraps, so the tightest fit starts just past the widest empty stretch.
        // Without this, San Francisco and Saigon frame the Atlantic with both off-screen.
        let longitudes = usable.map(\.longitude).sorted()
        var widestGap = longitudes[0] + 360 - longitudes[longitudes.count - 1]
        var arcStart = longitudes[0]
        for (west, east) in zip(longitudes, longitudes.dropFirst()) where east - west > widestGap {
            widestGap = east - west
            arcStart = east
        }
        let arcWidth = 360 - widestGap
        var centerLongitude = arcStart + arcWidth / 2
        if centerLongitude > 180 {
            centerLongitude -= 360
        }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: centerLongitude
        )
        let latitudeDelta = (maxLat - minLat) * boundingBoxPadding
        let longitudeDelta = arcWidth * boundingBoxPadding

        return snapshotSafe(
            MKCoordinateRegion(
                center: center,
                span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
            )
        )
    }

    /// Clamps a region so MapKit will accept it for `setRegion:` / `MapCameraPosition.region`.
    static func snapshotSafe(_ region: MKCoordinateRegion) -> MKCoordinateRegion {
        var centerLatitude = region.center.latitude
        var centerLongitude = region.center.longitude
        var latitudeDelta = region.span.latitudeDelta
        var longitudeDelta = region.span.longitudeDelta

        guard centerLatitude.isFinite, centerLongitude.isFinite else {
            return fallbackRegion
        }

        centerLatitude = min(max(centerLatitude, -90), 90)
        centerLongitude = wrappedLongitude(centerLongitude)

        if !latitudeDelta.isFinite || latitudeDelta <= 0 {
            latitudeDelta = minimumDelta
        }
        if !longitudeDelta.isFinite || longitudeDelta <= 0 {
            longitudeDelta = minimumDelta
        }

        latitudeDelta = min(max(latitudeDelta, minimumDelta), maximumLatitudeDelta)
        longitudeDelta = min(max(longitudeDelta, minimumDelta), maximumLongitudeDelta)

        // Keep the region from extending past the poles; some MapKit builds
        // still reject an otherwise finite span that crosses ±90.
        if abs(centerLatitude) + latitudeDelta / 2 > 90 {
            let allowedHalf = max(90 - abs(centerLatitude), minimumDelta / 2)
            latitudeDelta = min(latitudeDelta, allowedHalf * 2)
            let sign: Double = centerLatitude >= 0 ? 1 : -1
            centerLatitude = sign * (90 - latitudeDelta / 2)
        }

        let sanitized = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: centerLatitude, longitude: centerLongitude),
            span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
        )
        return isSnapshotSafe(sanitized) ? sanitized : fallbackRegion
    }

    /// Whether MapKit will accept this region without throwing from `setRegion:`.
    static func isSnapshotSafe(_ region: MKCoordinateRegion) -> Bool {
        let latitude = region.center.latitude
        let longitude = region.center.longitude
        let latitudeDelta = region.span.latitudeDelta
        let longitudeDelta = region.span.longitudeDelta

        guard latitude.isFinite, longitude.isFinite, latitudeDelta.isFinite, longitudeDelta.isFinite else {
            return false
        }
        guard abs(latitude) <= 90, abs(longitude) <= 180 else {
            return false
        }
        guard latitudeDelta > 0, latitudeDelta <= maximumLatitudeDelta else {
            return false
        }
        guard longitudeDelta > 0, longitudeDelta <= maximumLongitudeDelta else {
            return false
        }
        return true
    }

    /// Coordinates MapKit can project: finite, latitude in ±90, longitude in ±180.
    static func isUsableCoordinate(_ coordinate: CLLocationCoordinate2D) -> Bool {
        CLLocationCoordinate2DIsValid(coordinate)
            && coordinate.latitude.isFinite
            && coordinate.longitude.isFinite
    }

    /// Wraps an arbitrary longitude into (−180, 180].
    private static func wrappedLongitude(_ longitude: Double) -> Double {
        var wrapped = longitude.truncatingRemainder(dividingBy: 360)
        if wrapped > 180 {
            wrapped -= 360
        } else if wrapped <= -180 {
            wrapped += 360
        }
        return wrapped
    }
}

/// Which recorded fixes a drawn route may pass through.
///
/// The same rule Heat, Fog, and stay inference use: a fix reported worse than 100 m is
/// kilometres off often enough to draw a detour that never happened. Negative accuracy
/// means the fix is invalid. Zero stays, because many imports store it when the file
/// carries no accuracy at all.
enum RouteFixAccuracy {
    static let maximumHorizontalAccuracy: CLLocationAccuracy = 100

    /// Part of every route cache signature, so geometry built under an older rule is rebuilt.
    static let ruleVersion = "fix-accuracy-100m-v1"

    static func isUsable(_ sample: LocationSample) -> Bool {
        sample.horizontalAccuracy >= 0
            && sample.horizontalAccuracy <= maximumHorizontalAccuracy
            && CLLocationCoordinate2DIsValid(sample.coordinate)
    }
}

enum MoveRouteGeometry {
    private static let routeMatchingVersion = "route-v10-great-circle"

    /// The path a trip is drawn along before any road matching: its start, the fixes
    /// `RouteFixAccuracy` accepts, and its end. When that leaves fewer than two points the
    /// trip's own endpoints are used, so a trip is never drawn as nothing.
    static func rawCoordinates(for move: MoveSegment) -> [CLLocationCoordinate2D] {
        let samples = move.samples.preferredRouteDisplaySamples
            .sorted(by: { $0.timestamp < $1.timestamp })
        let accurateFixes = samples.filter(RouteFixAccuracy.isUsable)
        let accurateCoordinates = accurateFixes.map(\.coordinate)
        let dedupeDistance = rawCoordinateDedupeDistance(for: move)

        if move.usesHealthWorkoutRoute, accurateCoordinates.count > 1 {
            return RouteCoordinateOps.dedupeSequentialCoordinates(
                accurateCoordinates,
                minimumDistanceMeters: dedupeDistance
            )
        }

        let (start, end) = reachableEndpoints(of: move, fixes: accurateFixes)
        var coordinates: [CLLocationCoordinate2D] = []
        if let start {
            coordinates.append(start)
        }
        coordinates.append(contentsOf: accurateCoordinates)
        if let end {
            coordinates.append(end)
        }

        let deduped = RouteCoordinateOps.dedupeSequentialCoordinates(
            coordinates,
            minimumDistanceMeters: dedupeDistance
        )
        guard deduped.count < 2 else { return deduped }

        let endpoints = [start ?? samples.first?.coordinate, end ?? samples.last?.coordinate].compactMap { $0 }
        return RouteCoordinateOps.dedupeSequentialCoordinates(endpoints, minimumDistanceMeters: dedupeDistance)
    }

    /// No ground trip covers distance faster than this; a plane's endpoints may be this far
    /// apart per second of the gap.
    static let groundSpeedLimit: CLLocationDistance = 111 // about 400 km/h
    static let planeSpeedLimit: CLLocationDistance = 300  // about 1,080 km/h
    /// Distance an endpoint may lie from the trip's nearest fix in no time at all: a stop's
    /// centre is not where the first fix was taken.
    static let endpointSlackMeters: CLLocationDistance = 25_000

    /// The trip's start and end stops, each only when the trip's own fixes could have got there
    /// in time. Imported history links some trips to the stop before an unrecorded flight or a
    /// gap of days: a "walk" whose fixes are all in Beijing started at SFO, and drawing stop to
    /// fixes painted a line across the Pacific into Routes, Heat, and Fog (Dec 3, 2026). Without
    /// fixes to judge by, both stops are kept.
    static func reachableEndpoints(
        of move: MoveSegment,
        fixes: [LocationSample]
    ) -> (start: CLLocationCoordinate2D?, end: CLLocationCoordinate2D?) {
        let start = move.startPlace?.coordinate
        let end = move.endPlace?.coordinate
        guard let first = fixes.first, let last = fixes.last else { return (start, end) }
        let speed = move.transportMode == .plane ? planeSpeedLimit : groundSpeedLimit
        func reachable(_ place: CLLocationCoordinate2D, _ fix: LocationSample, _ time: Date) -> Bool {
            let reach = max(endpointSlackMeters, speed * abs(fix.timestamp.timeIntervalSince(time)))
            return RouteCoordinateOps.distanceMeters(from: place, to: fix.coordinate) <= reach
        }
        return (
            start.flatMap { reachable($0, first, move.startDate) ? $0 : nil },
            end.flatMap { reachable($0, last, move.endDate) ? $0 : nil }
        )
    }

    /// Whether two fixes in a row lie farther apart than the trip's mode covers in the time
    /// between them. Imported history has an "automotive" trip with one fix in San Francisco and
    /// the next in Saigon; joined, they drew a band across the Pacific (Dec 3, 2026).
    static func hasImpossibleHop(_ fixes: [LocationSample], mode: TransportMode) -> Bool {
        let speed = mode == .plane ? planeSpeedLimit : groundSpeedLimit
        return zip(fixes, fixes.dropFirst()).contains { a, b in
            let reach = max(endpointSlackMeters, speed * abs(b.timestamp.timeIntervalSince(a.timestamp)))
            return RouteCoordinateOps.distanceMeters(from: a.coordinate, to: b.coordinate) > reach
        }
    }

    static func rawCoordinateDedupeDistance(for move: MoveSegment) -> CLLocationDistance {
        move.usesHealthWorkoutRoute ? 0 : 6
    }

    static func highAccuracyDisplayDedupeDistance(for move: MoveSegment) -> CLLocationDistance {
        move.usesHealthWorkoutRoute ? 0 : 4
    }

    static func cacheSignature(for move: MoveSegment, fallback: [CLLocationCoordinate2D]) -> String {
        var components: [String] = [
            routeMatchingVersion,
            RouteFixAccuracy.ruleVersion,
            move.id.uuidString,
            move.transportMode.rawValue,
            String(Int(move.timelineStartDate.timeIntervalSince1970.rounded())),
            String(Int(move.endDate.timeIntervalSince1970.rounded())),
            String(fallback.count)
        ]

        components.reserveCapacity(components.count + fallback.count)
        components.append(contentsOf: fallback.map { coordinate in
            let latitude = Int((coordinate.latitude * 10_000).rounded())
            let longitude = Int((coordinate.longitude * 10_000).rounded())
            return "\(latitude):\(longitude)"
        })

        return components.joined(separator: "|")
    }

    static func cacheKey(for move: MoveSegment, fallback: [CLLocationCoordinate2D]) -> Int {
        var hasher = Hasher()
        hasher.combine(routeMatchingVersion)
        hasher.combine(RouteFixAccuracy.ruleVersion)
        hasher.combine(move.id)
        hasher.combine(move.transportMode.rawValue)
        hasher.combine(Int(move.timelineStartDate.timeIntervalSince1970.rounded()))
        hasher.combine(Int(move.endDate.timeIntervalSince1970.rounded()))
        hasher.combine(fallback.count)

        for coordinate in fallback {
            hasher.combine(Int((coordinate.latitude * 10_000).rounded()))
            hasher.combine(Int((coordinate.longitude * 10_000).rounded()))
        }

        return hasher.finalize()
    }
}

extension MoveSegment {
    var hasManualRouteCoordinates: Bool {
        manualRouteCoordinatesData != nil
    }

    var manualRouteCoordinates: [CLLocationCoordinate2D]? {
        let coordinates = RouteCoordinateStorage.decode(manualRouteCoordinatesData)
        return coordinates.count > 1 ? coordinates : nil
    }

    var preferredRouteCoordinates: [CLLocationCoordinate2D]? {
        manualRouteCoordinates
    }

    func storeManualRouteCoordinates(_ coordinates: [CLLocationCoordinate2D]) {
        manualRouteCoordinatesData = RouteCoordinateStorage.encode(coordinates)
    }

    func clearManualRouteCoordinates() {
        manualRouteCoordinatesData = nil
    }

    var routeDisplayTint: Color {
        MovesPalette.transport(transportMode)
    }
}

enum RouteCoordinateOps {
    static func mapPolylineSegments(
        _ coordinates: [CLLocationCoordinate2D]
    ) -> [[CLLocationCoordinate2D]] {
        let coordinates = coordinates.filter(CLLocationCoordinate2DIsValid)
        guard let first = coordinates.first else { return [] }
        var segments: [[CLLocationCoordinate2D]] = []
        var current = [first]

        for coordinate in coordinates.dropFirst() {
            if let previous = current.last, crossesAntimeridian(from: previous, to: coordinate) {
                let split = antimeridianSplit(from: previous, to: coordinate)
                current.append(split.edgeCoordinate)
                if current.count > 1 { segments.append(current) }
                current = [split.oppositeEdgeCoordinate, coordinate]
            } else {
                current.append(coordinate)
            }
        }

        if current.count > 1 { segments.append(current) }
        return segments
    }

    static func crossesAntimeridian(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D
    ) -> Bool {
        abs(end.longitude - start.longitude) > 180
    }

    private static func antimeridianSplit(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D
    ) -> (edgeCoordinate: CLLocationCoordinate2D, oppositeEdgeCoordinate: CLLocationCoordinate2D) {
        var unwrappedEnd = end.longitude
        if unwrappedEnd - start.longitude > 180 {
            unwrappedEnd -= 360
        } else if unwrappedEnd - start.longitude < -180 {
            unwrappedEnd += 360
        }

        let boundary = unwrappedEnd > 180 ? 180.0 : -180.0
        let denominator = unwrappedEnd - start.longitude
        let fraction = denominator == 0
            ? 0.5
            : min(max((boundary - start.longitude) / denominator, 0), 1)
        let latitude = start.latitude + ((end.latitude - start.latitude) * fraction)
        let edge = CLLocationCoordinate2D(latitude: latitude, longitude: boundary)
        let opposite = CLLocationCoordinate2D(latitude: latitude, longitude: -boundary)
        return (edge, opposite)
    }


    static func dedupeSequentialCoordinates(
        _ coordinates: [CLLocationCoordinate2D],
        minimumDistanceMeters: CLLocationDistance
    ) -> [CLLocationCoordinate2D] {
        guard let first = coordinates.first else { return [] }

        var deduped: [CLLocationCoordinate2D] = [first]
        deduped.reserveCapacity(coordinates.count)

        for coordinate in coordinates.dropFirst() {
            if distanceMeters(from: deduped[deduped.count - 1], to: coordinate) < minimumDistanceMeters {
                continue
            }
            deduped.append(coordinate)
        }

        if deduped.count == 1,
           let last = coordinates.last,
           distanceMeters(from: first, to: last) > 0 {
            deduped.append(last)
        }

        return deduped
    }

    static func sampleAnchors(
        from coordinates: [CLLocationCoordinate2D],
        maximumCount: Int
    ) -> [CLLocationCoordinate2D] {
        sampleAnchorIndices(from: coordinates, maximumCount: maximumCount)
            .map { coordinates[$0] }
    }

    static func sampleAnchorIndices(
        from coordinates: [CLLocationCoordinate2D],
        maximumCount: Int
    ) -> [Int] {
        guard !coordinates.isEmpty else { return [] }
        guard maximumCount > 1 else { return [coordinates.startIndex] }
        guard coordinates.count > maximumCount else {
            return Array(coordinates.indices)
        }

        let step = Double(coordinates.count - 1) / Double(maximumCount - 1)
        var sampledIndices: [Int] = []
        sampledIndices.reserveCapacity(maximumCount)

        for index in 0..<maximumCount {
            let rawIndex = Int((Double(index) * step).rounded(.toNearestOrAwayFromZero))
            sampledIndices.append(min(rawIndex, coordinates.count - 1))
        }

        var dedupedIndices: [Int] = []
        dedupedIndices.reserveCapacity(sampledIndices.count)

        for index in sampledIndices {
            guard dedupedIndices.last != index else { continue }

            let isEndpoint = index == coordinates.startIndex || index == coordinates.index(before: coordinates.endIndex)
            if !isEndpoint,
               let previousIndex = dedupedIndices.last,
               distanceMeters(from: coordinates[previousIndex], to: coordinates[index]) < 25 {
                continue
            }

            dedupedIndices.append(index)
        }

        let lastIndex = coordinates.index(before: coordinates.endIndex)
        if dedupedIndices.last != lastIndex {
            dedupedIndices.append(lastIndex)
        }

        return dedupedIndices
    }

    static func append(_ coordinates: [CLLocationCoordinate2D], to route: inout [CLLocationCoordinate2D]) {
        guard !coordinates.isEmpty else { return }

        if route.isEmpty {
            route.append(contentsOf: coordinates)
            return
        }

        let first = coordinates[coordinates.startIndex]
        if let last = route.last, distanceMeters(from: last, to: first) < 4 {
            route.append(contentsOf: coordinates.dropFirst())
            return
        }

        route.append(contentsOf: coordinates)
    }

    static func distanceMeters(
        from lhs: CLLocationCoordinate2D,
        to rhs: CLLocationCoordinate2D
    ) -> CLLocationDistance {
        CLLocation(latitude: lhs.latitude, longitude: lhs.longitude)
            .distance(from: CLLocation(latitude: rhs.latitude, longitude: rhs.longitude))
    }
}

/// Spherical interpolation adapted from upstream, including a stable antipodal fallback.
/// This is an estimated path; original fixes and exported observations remain unchanged.
enum PlaneRouteGeometry {
    static func arcCoordinates(from fallback: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
        guard let start = fallback.first, let end = fallback.last,
              CLLocationCoordinate2DIsValid(start), CLLocationCoordinate2DIsValid(end) else { return fallback }
        return greatCircleCoordinates(from: start, to: end)
    }

    static func greatCircleCoordinates(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D,
                                       maximumPointCount: Int = 72) -> [CLLocationCoordinate2D] {
        func vector(_ c: CLLocationCoordinate2D) -> SIMD3<Double> {
            let lat = c.latitude * .pi / 180, lon = c.longitude * .pi / 180
            return SIMD3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
        }
        func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { a.x*b.x + a.y*b.y + a.z*b.z }
        let a = vector(start), b = vector(end)
        let cosine = min(1, max(-1, dot(a, b)))
        let angle = acos(cosine)
        guard angle > 0.000001 else { return [start, end] }
        var tangent = b - a * cosine
        var length = sqrt(dot(tangent, tangent))
        if length < 1e-10 {
            let axis = abs(a.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(0, 1, 0)
            tangent = axis - a * dot(axis, a)
            length = sqrt(dot(tangent, tangent))
        }
        tangent /= length
        let count = max(2, min(maximumPointCount, max(8, Int(angle * 180 / .pi / 3))))
        return (0...count).map { index in
            if index == 0 { return start }
            if index == count { return end }
            let t = angle * Double(index) / Double(count)
            let v = a * cos(t) + tangent * sin(t)
            return CLLocationCoordinate2D(latitude: atan2(v.z, hypot(v.x, v.y)) * 180 / .pi,
                                          longitude: atan2(v.y, v.x) * 180 / .pi)
        }
    }
}

@MainActor
enum ManualRouteGeometry {
    static func waypoints(
        for route: [CLLocationCoordinate2D],
        transportMode: TransportMode
    ) -> [CLLocationCoordinate2D] {
        guard route.count > 1 else { return route }

        if transportMode == .boat {
            return RouteCoordinateOps.sampleAnchors(from: route, maximumCount: 8)
        }

        return RoadRouteMatcher.routeAnchors(for: route, transportMode: transportMode)
    }

    static func editAnchors(
        currentRoute: [CLLocationCoordinate2D],
        draggedCoordinate: CLLocationCoordinate2D,
        transportMode: TransportMode,
        closestIndex: Int
    ) -> [CLLocationCoordinate2D] {
        guard currentRoute.count > 1 else {
            return currentRoute
        }

        var anchors = waypoints(for: currentRoute, transportMode: transportMode)
        let insertionIndex = nearestInsertionIndex(
            in: anchors,
            originalRoute: currentRoute,
            closestIndex: closestIndex
        )
        anchors.insert(draggedCoordinate, at: insertionIndex)
        return RouteCoordinateOps.dedupeSequentialCoordinates(
            anchors,
            minimumDistanceMeters: transportMode == .boat ? 3 : 6
        )
    }

    static func previewAnchors(
        currentRoute: [CLLocationCoordinate2D],
        draggedCoordinate: CLLocationCoordinate2D,
        transportMode: TransportMode,
        closestIndex: Int
    ) -> [CLLocationCoordinate2D] {
        guard currentRoute.count > 1 else {
            return currentRoute
        }

        let anchors = editAnchors(
            currentRoute: currentRoute,
            draggedCoordinate: draggedCoordinate,
            transportMode: transportMode,
            closestIndex: closestIndex
        )

        if transportMode == .boat {
            return splineCoordinates(for: anchors)
        }

        return anchors
    }

    static func committedCoordinates(
        currentRoute: [CLLocationCoordinate2D],
        draggedCoordinate: CLLocationCoordinate2D,
        transportMode: TransportMode,
        closestIndex: Int
    ) async -> [CLLocationCoordinate2D] {
        guard currentRoute.count > 1 else {
            return currentRoute
        }

        if transportMode == .boat {
            return previewAnchors(
                currentRoute: currentRoute,
                draggedCoordinate: draggedCoordinate,
                transportMode: transportMode,
                closestIndex: closestIndex
            )
        }

        let anchors = editAnchors(
            currentRoute: currentRoute,
            draggedCoordinate: draggedCoordinate,
            transportMode: transportMode,
            closestIndex: closestIndex
        )
        return await RoadRouteMatcher.matchedManualCoordinates(
            for: anchors,
            transportMode: transportMode
        )
    }

    private static func nearestInsertionIndex(
        in anchors: [CLLocationCoordinate2D],
        originalRoute: [CLLocationCoordinate2D],
        closestIndex: Int
    ) -> Int {
        guard anchors.count > 1 else { return anchors.endIndex }
        guard !originalRoute.isEmpty else { return anchors.endIndex }

        let clampedIndex = min(max(closestIndex, 0), originalRoute.count - 1)
        let closestCoordinate = originalRoute[clampedIndex]

        let nearestAnchorIndex = anchors.enumerated().min { lhs, rhs in
            RouteCoordinateOps.distanceMeters(from: lhs.element, to: closestCoordinate)
                < RouteCoordinateOps.distanceMeters(from: rhs.element, to: closestCoordinate)
        }?.offset ?? anchors.count / 2

        if nearestAnchorIndex == 0 { return 1 }
        if nearestAnchorIndex >= anchors.count - 1 { return anchors.count - 1 }
        return nearestAnchorIndex
    }

    private static func splineCoordinates(for anchors: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
        guard anchors.count > 2 else {
            return anchors
        }

        var coordinates: [CLLocationCoordinate2D] = []
        coordinates.reserveCapacity(anchors.count * 12)

        for index in 0..<(anchors.count - 1) {
            let p0 = anchors[max(index - 1, 0)]
            let p1 = anchors[index]
            let p2 = anchors[index + 1]
            let p3 = anchors[min(index + 2, anchors.count - 1)]

            for step in 0..<12 {
                let t = Double(step) / 12.0
                coordinates.append(catmullRom(p0: p0, p1: p1, p2: p2, p3: p3, t: t))
            }
        }

        if let last = anchors.last {
            coordinates.append(last)
        }

        return RouteCoordinateOps.dedupeSequentialCoordinates(
            coordinates,
            minimumDistanceMeters: 3
        )
    }

    private static func catmullRom(
        p0: CLLocationCoordinate2D,
        p1: CLLocationCoordinate2D,
        p2: CLLocationCoordinate2D,
        p3: CLLocationCoordinate2D,
        t: Double
    ) -> CLLocationCoordinate2D {
        let t2 = t * t
        let t3 = t2 * t

        func value(_ v0: Double, _ v1: Double, _ v2: Double, _ v3: Double) -> Double {
            0.5 * (
                (2 * v1) +
                (-v0 + v2) * t +
                (2 * v0 - 5 * v1 + 4 * v2 - v3) * t2 +
                (-v0 + 3 * v1 - 3 * v2 + v3) * t3
            )
        }

        return CLLocationCoordinate2D(
            latitude: value(p0.latitude, p1.latitude, p2.latitude, p3.latitude),
            longitude: value(p0.longitude, p1.longitude, p2.longitude, p3.longitude)
        )
    }
}

