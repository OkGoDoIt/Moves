import Foundation

enum DistanceActivity: String, CaseIterable, Codable, Sendable {
    case walking = "Walking", running = "Running", cycling = "Cycling", travel = "Travel"

    init?(_ mode: TransportMode) {
        switch mode {
        case .walking: self = .walking
        case .running: self = .running
        case .cycling: self = .cycling
        default: return nil
        }
    }
}

enum CardLook: String, CaseIterable {
    case orbit = "Orbit", atlas = "Atlas", track = "Track"
}

enum CardHighlight: String, CaseIterable {
    case none, days, streak, time, best
    var title: String {
        switch self {
        case .none: "No extra stat"
        case .days: "Active days"
        case .streak: "Longest streak"
        case .time: "Time moving"
        case .best: "Best day"
        }
    }
}

/// Summarize filed days while Insights still has its plain value records. Keep only
/// totals for each month, year, and the full history. No individual dates or routes.
struct DistanceTotals: Equatable, Sendable {
    private struct Summary: Equatable, Sendable {
        var firstYear: Int
        var meters = 0.0
        var seconds = 0.0
        var best = 0.0
        var days = 0
        var streak = 0
        private var run = 0
        private var last = 0

        init(year: Int) { firstYear = year }

        mutating func add(ordinal: Int, meters: Double, seconds: Double) {
            self.meters += meters
            self.seconds += seconds
            best = max(best, meters)
            if InsightsSnapshotBuilder.isActiveDay(distanceMeters: meters) {
                days += 1
                run = last + 1 == ordinal ? run + 1 : 1
                last = ordinal
                streak = max(streak, run)
            }
        }

        func value(_ highlight: CardHighlight) -> Int? {
            switch highlight {
            case .none: nil
            case .days: days
            case .streak: streak
            case .time: Int(min(999_999_999, (seconds / 60).rounded()))
            case .best: DistanceTotals.rounded(best)
            }
        }
    }
    private var totals: [DistanceActivity: [Int: Summary]] = [:]
    let year: Int
    let month: Int

    init(days: [InsightsDayRecord] = [], now: Date = .now, zone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        year = calendar.component(.year, from: now)
        month = year * 100 + calendar.component(.month, from: now)
        let byDay = Dictionary(grouping: days.filter { !$0.moves.isEmpty && $0.dayStart <= now }) {
            calendar.startOfDay(for: $0.dayStart)
        }
        for date in byDay.keys.sorted() {
            let y = calendar.component(.year, from: date)
            let period = y * 100 + calendar.component(.month, from: date)
            guard let ordinal = calendar.ordinality(of: .day, in: .era, for: date) else { continue }
            var daily: [DistanceActivity: (meters: Double, seconds: Double)] = [:]
            for day in byDay[date] ?? [] {
                for move in day.moves {
                    let meters = move.distanceMeters
                    guard move.mode != .stationary, meters > 0, meters.isFinite else { continue }
                    let seconds = move.duration.isFinite ? max(0, move.duration) : 0
                    if let activity = DistanceActivity(move.mode) {
                        daily[activity, default: (0,0)].meters += meters
                        daily[activity, default: (0,0)].seconds += seconds
                    }
                    daily[.travel, default: (0,0)].meters += meters
                    daily[.travel, default: (0,0)].seconds += seconds
                }
            }
            for (activity, values) in daily {
                for key in [0, y, period] {
                    totals[activity, default: [:]][key, default: Summary(year: y)]
                        .add(ordinal: ordinal, meters: values.meters, seconds: values.seconds)
                }
            }
        }
    }

    func card(for activity: DistanceActivity, period: Int = 0, look: CardLook = .orbit,
              highlight: CardHighlight = .none) -> DistanceCard {
        let end = period == 0 ? year : (period > 9999 ? period / 100 : period)
        let value = totals[activity]?[period] ?? Summary(year: end)
        return DistanceCard(activity: activity, tenthsKm: Self.rounded(value.meters),
                            start: value.firstYear, end: end, look: look, month: period > 9999 ? period : nil,
                            highlight: highlight, extra: value.value(highlight))
    }

    func score(for activity: DistanceActivity, month: Int) -> Int {
        Self.rounded(totals[activity]?[month]?.meters ?? 0)
    }

    private static func rounded(_ meters: Double) -> Int {
        Int(min(999_999_999, (meters / 100).rounded()))
    }
}

struct DistanceCard: Hashable, Sendable {
    let activity: DistanceActivity
    let tenthsKm: Int
    let start: Int
    let end: Int
    var look: CardLook = .orbit
    var month: Int?
    var highlight: CardHighlight = .none
    var extra: Int?

    var marathonCount: Double { Double(tenthsKm) * 100 / YearReviewFormat.marathonMeters }
    var marathonText: String {
        if marathonCount > 0 && marathonCount < 0.005 { return "<0.01" }
        return marathonCount.formatted(.number.precision(.fractionLength(marathonCount < 10 ? 2 : 1)))
    }
    func detail(metric: Bool) -> (value: String, label: String) {
        if let extra {
            let title = highlight.title
            switch highlight {
            case .days: return (extra.formatted(), title)
            case .streak: return (extra == 1 ? "1 day" : "\(extra.formatted()) days", title)
            case .time:
                return (extra < 60 ? "\(extra) min" : "\((extra / 60).formatted()) h \(extra % 60) m", title)
            case .best: return (Self.distance(extra, metric: metric), title)
            case .none: break
            }
        }
        if look == .track {
            let meters = (ceil(marathonCount.nextUp) - marathonCount) * YearReviewFormat.marathonMeters
            return (Self.distance(Int((meters / 100).rounded()), metric: metric), "To the next one")
        }
        return (Self.distance(remaining, compact: true, metric: metric), goal)
    }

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
    var years: String {
        if let month {
            let calendar = Calendar(identifier: .gregorian)
            if let date = calendar.date(from: DateComponents(year: end, month: month % 100)) {
                return date.formatted(.dateTime.month(.abbreviated).year())
            }
        }
        return start == end ? String(start) : "\(start) – \(end)"
    }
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
        if look != .orbit { parts.fragment? += "&look=\(look.rawValue)" }
        if let month { parts.fragment? += "&month=\(month)" }
        if let extra, highlight != .none { parts.fragment? += "&stat=\(highlight.rawValue).\(extra)" }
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
