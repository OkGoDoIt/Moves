import Foundation

enum DistanceActivity: String, CaseIterable, Codable, Sendable {
    case walking = "Walking", running = "Running", cycling = "Cycling"

    init?(_ mode: TransportMode) {
        switch mode {
        case .walking: self = .walking
        case .running: self = .running
        case .cycling: self = .cycling
        default: return nil
        }
    }
}

/// Read only the value records Insights has already copied. Neither sharing path
/// receives a SwiftData context, a route, a place, or an array of daily records.
struct DistanceTotals: Equatable, Sendable {
    private struct ActivityTotals: Equatable, Sendable {
        var firstYear: Int
        var meters = 0.0
        var months: [Int: Double] = [:]
    }
    private var totals: [DistanceActivity: ActivityTotals] = [:]
    private var year: Int

    init(days: [InsightsDayRecord] = [], now: Date = .now, zone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        year = calendar.component(.year, from: now)
        for day in days where day.dayStart <= now {
            guard !day.moves.isEmpty else { continue }
            let y = calendar.component(.year, from: day.dayStart)
            let month = y * 100 + calendar.component(.month, from: day.dayStart)
            for move in day.moves {
                let meters = move.distanceMeters
                guard let activity = DistanceActivity(move.mode), meters > 0, meters.isFinite else { continue }
                totals[activity, default: ActivityTotals(firstYear: y)].firstYear =
                    min(y, totals[activity]?.firstYear ?? y)
                totals[activity]?.meters += meters
                totals[activity]?.months[month, default: 0] += meters
            }
        }
    }

    func card(for activity: DistanceActivity) -> DistanceCard {
        let value = totals[activity]
        return DistanceCard(activity: activity, tenthsKm: Self.rounded(value?.meters ?? 0),
                            start: value?.firstYear ?? year, end: year)
    }

    func score(for activity: DistanceActivity, month: Int) -> Int {
        Self.rounded(totals[activity]?.months[month] ?? 0)
    }

    private static func rounded(_ meters: Double) -> Int {
        Int(min(999_999_999, (meters / 100).rounded()))
    }
}

struct DistanceCard: Equatable, Sendable {
    let activity: DistanceActivity
    let tenthsKm: Int
    let start: Int
    let end: Int

    // The same lap length as Year in review, at the precision shared in links.
    static let lap = Int((YearReviewFormat.earthCircumferenceMeters / 100).rounded())
    var laps: Int { tenthsKm / Self.lap }
    var progress: Double {
        let rest = tenthsKm % Self.lap
        return rest == 0 && laps > 0 ? 1 : Double(rest) / Double(Self.lap)
    }
    var percent: String {
        if progress == 1 { return "100%" }
        if progress > 0, progress < 0.0005 { return "<0.1%" }
        return min(99.9, progress * 100).formatted(.number.precision(.fractionLength(1))) + "%"
    }
    var caption: String {
        if laps == 0 { return "of the way around Earth" }
        if progress == 1 { return laps == 1 ? "1 lap around Earth" : "\(laps) laps around Earth" }
        return "of lap \(laps + 1) around Earth"
    }
    var years: String { start == end ? String(start) : "\(start) – \(end)" }
    var remaining: Int { Self.lap - tenthsKm % Self.lap }
    var goal: String { laps == 0 ? "To the first lap" : "To lap \(laps + 1)" }

    static func distance(_ value: Int, compact: Bool = false, metric: Bool) -> String {
        let amount = Double(value) / (metric ? 10 : 16.09344)
        let digits = compact && value >= 10_000 && value.isMultiple(of: 10) && metric ? 0 : 1
        return amount.formatted(.number.precision(.fractionLength(digits))) + (metric ? " km" : " mi")
    }

    func link(base: URL, metric: Bool) -> URL {
        var parts = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        parts.fragment = "card=\(activity.rawValue).\(tenthsKm).\(start).\(end)&unit=\(metric ? "km" : "mi")"
        return parts.url!
    }
}

enum DistanceHost {
    private static func base(_ key: String) -> URL? {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["MOVES_LOCAL_DISTANCE"] == "1" {
            return URL(string: "http://127.0.0.1:5184/")
        }
        #endif
        guard let host = Bundle.main.object(forInfoDictionaryKey: key) as? String, !host.isEmpty,
              let url = URL(string: "https://\(host)/"), url.host != nil else { return nil }
        return url
    }
    static let boards = base("MovesBoardHost")
    static let cards = boards ?? base("MovesCardHost")
}
