import CoreLocation
import Foundation

/// Numbers and dates as the rest of the app writes them: road units from the person's
/// region, "2 hr 5 min" durations, and speeds in mph or km/h.
enum YearReviewFlowFormat {
    static func distance(_ meters: Double) -> String {
        MovesStatisticsFormatting.distance(meters)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        MovesStatisticsFormatting.duration(seconds)
    }

    /// "14.2 mph" (km/h where metric) for meters per second; nil when there is no speed.
    static func speed(_ metersPerSecond: Double) -> String? {
        guard metersPerSecond.isFinite, metersPerSecond > 0 else { return nil }
        // A sentence wants "1.2 mph", not the timeline's compact "1.2mph".
        let usesMetric = Locale.current.measurementSystem == .metric
        let value = usesMetric ? metersPerSecond * 3.6 : metersPerSecond * 2.236_936
        let digits = value < 10 ? 1 : 0
        let number = value.formatted(.number.precision(.fractionLength(digits)))
        return number + (usesMetric ? " km/h" : " mph")
    }

    static func hours(_ hours: Double) -> String {
        MovesStatisticsFormatting.duration(hours * 3600)
    }

    /// "Mar 14". The year is the one on screen.
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "2026", never "2,026".
    static func year(_ year: Int) -> String {
        String(year)
    }

    static func percent(_ fraction: Double) -> String {
        let clamped = min(max(fraction.isFinite ? fraction : 0, 0), 1)
        return clamped.formatted(.percent.precision(.fractionLength(0)))
    }

    static func count(_ value: Int) -> String {
        value.formatted()
    }

    /// The airport code when there is one ("SFO"), else the place's name.
    static func endpoint(_ endpoint: YearReviewStats.Endpoint) -> String {
        if let code = endpoint.code, !code.isEmpty { return code }
        return endpoint.name
    }

    static func route(_ flight: YearReviewStats.Flight) -> String {
        YearReviewFlowKey.route.text(["from": endpoint(flight.from), "to": endpoint(flight.to)])
    }

    /// "Home → Ben Thanh Market", with "Somewhere" for an end that has no name.
    static func route(_ example: YearReviewQuestion.Example) -> String {
        let unknown = YearReviewFlowKey.somewhere.text()
        let near = { (city: String?) in named(city).map { YearReviewFlowKey.near.text(["city": $0]) } }
        return YearReviewFlowKey.route.text([
            "from": named(example.fromName) ?? near(example.fromCity) ?? unknown,
            "to": named(example.toName) ?? near(example.toCity) ?? unknown,
        ])
    }

    static func flag(_ countryCode: String?) -> String {
        PlacesGeography.flagEmoji(forCountryCode: countryCode)
    }

    /// A stop that never got a name carries its coordinates as one; those read as nothing.
    static func named(_ name: String?) -> String? {
        guard let name else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.wholeMatch(of: /-?\d{1,3}(\.\d+)?,\s*-?\d{1,3}(\.\d+)?/) == nil else { return nil }
        return trimmed
    }
}
