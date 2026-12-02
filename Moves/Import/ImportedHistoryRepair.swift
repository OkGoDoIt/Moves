import CoreLocation
import Foundation
import SwiftData

/// Makes imported history agree with itself.
///
/// The automatic rebuild leaves imported stops and trips alone, so whatever an import wrote
/// stays as written. A full Google Takeout (build 81) wrote rows that cannot all be true,
/// measured on Roger's twelve years of history. Trips that loop back to their own stop and
/// placeholder trips across gaps are taken out at import and by upgrade 10
/// (`removeImportedNonTrips`). This settles the rest:
///
/// - 53 pairs of stops that overlap. Most imported stays ran past their own trips: a stay
///   "until 21:57" whose trip out left at 20:53. The rest overlap a stop of a photo import.
/// - Long trips across a night with nothing recorded, which Google itself wrote as one
///   activity segment, such as eight hours of "walking" 690 m away from a hotel. Where the
///   trip's own fixes show the person still at the stop it left (or already at the one it
///   reaches), the stop keeps that time, which is the rule recorded fixes follow.
///
/// Stops and trips the person named, commented on, confirmed, corrected, or drew are never
/// moved, nothing recorded on the phone is touched, and nothing is deleted, so it can run
/// while the timeline is on screen.
struct ImportedHistoryRepair {
    struct Report: Equatable {
        var silencesGivenToStops = 0
        var staysFitToTrips = 0
        var overlapsTrimmed = 0

        var total: Int { silencesGivenToStops + staysFitToTrips + overlapsTrimmed }
    }

    /// A gap in a trip's fixes at least this long, at the stop it left or reached, is time at that stop.
    static let silenceMinimum: TimeInterval = 45 * 60
    /// A fix this close to a stop puts the person there.
    static let atStopDistance: CLLocationDistance = 300
    /// Stops that overlap by less than this read as touching.
    static let overlapTolerance: TimeInterval = 60

    let repository: SwiftDataTimelineRepository
    let context: ModelContext

    /// - Parameter range: Only rows starting inside it (with a day either side), as after an
    ///   import; nil repairs the whole history.
    func run(within range: DateInterval? = nil) throws -> Report {
        var report = Report()
        report.silencesGivenToStops = try giveSilencesToStops(within: range)
        report.staysFitToTrips = try fitStaysToTrips(within: range)
        // Ending one overlap can bring the next pair together; a few passes settle it.
        for _ in 0..<3 {
            let trimmed = try trimOverlaps(within: range)
            report.overlapsTrimmed += trimmed
            if trimmed == 0 { break }
        }
        return report
    }

    // MARK: Rows

    private func padded(_ range: DateInterval?) -> (start: Date, end: Date) {
        guard let range else { return (.distantPast, .distantFuture) }
        return (range.start.addingTimeInterval(-24 * 60 * 60), range.end.addingTimeInterval(24 * 60 * 60))
    }

    private func liveMoves(within range: DateInterval?) throws -> [MoveSegment] {
        let (start, end) = padded(range)
        let imported = TimelineItemOrigin.imported.rawValue
        let descriptor = FetchDescriptor<MoveSegment>(
            predicate: #Predicate {
                $0.dayTimeline != nil && $0.originRaw == imported && $0.startDate >= start && $0.startDate <= end
            },
            sortBy: [SortDescriptor(\.startDate)]
        )
        return try context.fetch(descriptor).filter { !TimelineRetirement.isRetired($0) }
    }

    private func liveVisits(within range: DateInterval?) throws -> [VisitPlace] {
        let (start, end) = padded(range)
        let descriptor = FetchDescriptor<VisitPlace>(
            predicate: #Predicate { $0.dayTimeline != nil && $0.arrivalDate >= start && $0.arrivalDate <= end },
            sortBy: [SortDescriptor(\.arrivalDate)]
        )
        return try context.fetch(descriptor).filter { !TimelineRetirement.isRetired($0) }
    }

    static func isTouchedByPerson(_ move: MoveSegment) -> Bool {
        move.transportModeSource == .user
            || move.reviewState == .confirmed
            || move.manualRouteCoordinatesData != nil
            || !(move.comment ?? "").isEmpty
    }

    static func isTouchedByPerson(_ visit: VisitPlace) -> Bool {
        visit.assignmentSource == .user
            || visit.reviewState == .confirmed
            || !(visit.userLabel ?? "").isEmpty
            || !(visit.comment ?? "").isEmpty
    }

    private static func isAdjustable(_ visit: VisitPlace) -> Bool {
        visit.origin == .imported && !isTouchedByPerson(visit)
    }

    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    /// Files a trip on the day it now starts, where it starts.
    private func refile(_ move: MoveSegment) throws {
        let day = try repository.dayTimeline(for: move.startDate, at: move.startPlace?.coordinate)
        if move.dayTimeline?.persistentModelID != day.persistentModelID { move.dayTimeline = day }
    }

    /// Files a stop on the day it now begins, where it is.
    private func refile(_ visit: VisitPlace) throws {
        let day = try repository.dayTimeline(for: visit.arrivalDate, at: visit.coordinate)
        if visit.dayTimeline?.persistentModelID != day.persistentModelID { visit.dayTimeline = day }
    }

    private static func dropRouteCaches(of move: MoveSegment) {
        move.routeCacheSignature = nil
        move.routeCacheCoordinatesData = nil
        move.speedProfileData = nil
    }

    // MARK: 1. A night with nothing recorded, at one end of a trip

    /// Where a trip's own fixes keep the person at the stop it left for at least
    /// `silenceMinimum`, the trip leaves at the last of them and the stop lasts until then.
    /// The same at the stop it reaches.
    private func giveSilencesToStops(within range: DateInterval?) throws -> Int {
        var changed = 0
        for move in try liveMoves(within: range)
        where move.transportMode != .plane
            && move.endDate.timeIntervalSince(move.startDate) >= 2 * Self.silenceMinimum
            && !Self.isTouchedByPerson(move) {
            guard let start = move.startPlace, let end = move.endPlace else { continue }
            let fixes = move.samples
                .filter { $0.timestamp > move.startDate && $0.timestamp < move.endDate }
                .sorted { $0.timestamp < $1.timestamp }
            guard !fixes.isEmpty else { continue }

            // The last fix of the opening run still at the stop it left.
            var leftAt = move.startDate
            for fix in fixes {
                guard Self.distance(fix.coordinate, start.coordinate) <= Self.atStopDistance else { break }
                leftAt = fix.timestamp
            }
            // The first fix of the closing run already at the stop it reaches.
            var arrivedAt = move.endDate
            for fix in fixes.reversed() {
                guard Self.distance(fix.coordinate, end.coordinate) <= Self.atStopDistance else { break }
                arrivedAt = fix.timestamp
            }
            let leavesLater = leftAt.timeIntervalSince(move.startDate) >= Self.silenceMinimum && Self.isAdjustable(start)
            let arrivesEarlier = move.endDate.timeIntervalSince(arrivedAt) >= Self.silenceMinimum && Self.isAdjustable(end)
            guard leavesLater || arrivesEarlier else { continue }
            let newStart = leavesLater ? leftAt : move.startDate
            let newEnd = arrivesEarlier ? arrivedAt : move.endDate
            // A trip that never got away from its stop is not this case.
            guard newEnd > newStart else { continue }

            if leavesLater {
                move.startDate = newStart
                if (start.departureDate ?? .distantPast) < newStart { start.departureDate = newStart }
                try refile(move)
            }
            if arrivesEarlier {
                move.endDate = newEnd
                if end.arrivalDate > newEnd {
                    end.arrivalDate = newEnd
                    try refile(end)
                }
            }
            Self.dropRouteCaches(of: move)
            changed += 1
        }
        return changed
    }

    // MARK: 2. A stay that runs past its own trips

    /// An imported stay begins once its trip in has arrived and ends when its trip out leaves.
    private func fitStaysToTrips(within range: DateInterval?) throws -> Int {
        var changed = 0
        for visit in try liveVisits(within: range) where Self.isAdjustable(visit) {
            guard let departure = visit.departureDate else { continue }
            let leaves = visit.outgoingMoves.map(\.startDate).filter { $0 >= visit.arrivalDate }.min()
            let arrives = visit.incomingMoves.map(\.endDate).filter { $0 <= departure }.max()
            let newDeparture = min(departure, leaves ?? departure)
            let newArrival = min(max(visit.arrivalDate, arrives ?? visit.arrivalDate), newDeparture)
            guard newDeparture != departure || newArrival != visit.arrivalDate else { continue }
            visit.departureDate = newDeparture
            if newArrival != visit.arrivalDate {
                visit.arrivalDate = newArrival
                try refile(visit)
            }
            changed += 1
        }
        return changed
    }

    // MARK: 3. Stops that still overlap

    /// Of two overlapping stops where at least one is imported: a stop that holds another
    /// whole ends where the outing begins and resumes after it, as recorded stops do
    /// (`splitStopsAroundContainedOnes`). Otherwise one gives way: a stop the person named or
    /// confirmed never does, a photo stop gives way to an imported one, and of two imported
    /// stays the earlier ends when the later begins.
    private func trimOverlaps(within range: DateInterval?) throws -> Int {
        var trimmed = 0
        // Sorted here: the passes before changed times the fetch sorted on. Stops that begin
        // together come longest first, so the outcome never hangs on the store's order.
        let closed = try liveVisits(within: range)
            .filter { $0.departureDate != nil }
            .sorted {
                if $0.arrivalDate != $1.arrivalDate { return $0.arrivalDate < $1.arrivalDate }
                if $0.departureDate != $1.departureDate { return $0.departureDate! > $1.departureDate! }
                return $0.id.uuidString < $1.id.uuidString
            }
        for (a, b) in zip(closed, closed.dropFirst()) {
            guard let aEnd = a.departureDate, let bEnd = b.departureDate,
                  aEnd.timeIntervalSince(b.arrivalDate) > Self.overlapTolerance,
                  a.origin == .imported || b.origin == .imported
            else { continue }
            // Both begin together and one ends first: the longer one begins once the shorter ends.
            if abs(b.arrivalDate.timeIntervalSince(a.arrivalDate)) < 1 {
                let (shorter, longer) = bEnd <= aEnd ? (b, a) : (a, b)
                if let shorterEnd = shorter.departureDate,
                   !Self.isTouchedByPerson(longer), longer.origin != .sensor {
                    longer.arrivalDate = shorterEnd
                    try refile(longer)
                    trimmed += 1
                    continue
                }
            }
            if bEnd <= aEnd, b.arrivalDate > a.arrivalDate, a.origin != .sensor {
                try resume(a, after: b)
                trimmed += 1
                continue
            }
            let aMay = !Self.isTouchedByPerson(a) && a.origin != .sensor
            let bMay = !Self.isTouchedByPerson(b) && b.origin != .sensor
            // Which one gives way: the photo one when both may, else the earlier.
            let earlierGivesWay: Bool
            switch (aMay, bMay) {
            case (true, true): earlierGivesWay = !(b.origin == .photoInferred && a.origin == .imported)
            case (true, false): earlierGivesWay = true
            case (false, true): earlierGivesWay = false
            case (false, false): continue
            }
            if earlierGivesWay {
                guard b.arrivalDate > a.arrivalDate else { continue }
                a.departureDate = b.arrivalDate
            } else {
                // The later stop starts once the earlier ends, if anything of it is left.
                guard bEnd > aEnd else { continue }
                b.arrivalDate = aEnd
                try refile(b)
            }
            trimmed += 1
        }
        return trimmed
    }

    /// Ends `stop` where `outing` begins and, when at least a short stay is left after the
    /// outing, resumes it there as a stop of its own with the same name and place. Trips
    /// that left `stop` leave from where the person was last.
    private func resume(_ stop: VisitPlace, after outing: VisitPlace) throws {
        guard let departure = stop.departureDate, let backAt = outing.departureDate else { return }
        let leavesFrom: VisitPlace
        if departure.timeIntervalSince(backAt) >= SampleStayInference.Configuration().minimumStayDuration {
            let resumed = VisitPlace(
                arrivalDate: backAt,
                departureDate: departure,
                latitude: stop.latitude,
                longitude: stop.longitude,
                horizontalAccuracy: stop.horizontalAccuracy,
                userLabel: stop.userLabel,
                autoLabel: stop.autoLabel,
                comment: stop.comment
            )
            resumed.origin = stop.origin
            resumed.knownPlace = stop.knownPlace
            resumed.assignmentSource = stop.assignmentSource
            resumed.assignmentConfidence = stop.assignmentConfidence
            resumed.countryCode = stop.countryCode
            resumed.locality = stop.locality
            resumed.administrativeArea = stop.administrativeArea
            resumed.thoroughfare = stop.thoroughfare
            resumed.formattedAddress = stop.formattedAddress
            context.insert(resumed)
            resumed.dayTimeline = try repository.dayTimeline(for: backAt, at: resumed.coordinate)
            for photo in stop.photoAttachments
            where photo.visitPlace?.persistentModelID == stop.persistentModelID && photo.capturedAt >= backAt {
                photo.visitPlace = resumed
                photo.dayTimeline = resumed.dayTimeline
            }
            // The way back from the outing arrives at the resumed stop.
            for move in stop.incomingMoves where move.startDate >= outing.arrivalDate {
                move.endPlace = resumed
            }
            leavesFrom = resumed
        } else {
            leavesFrom = outing
        }
        for move in stop.outgoingMoves where move.startDate >= outing.arrivalDate {
            move.startPlace = leavesFrom
        }
        stop.departureDate = outing.arrivalDate
    }
}
