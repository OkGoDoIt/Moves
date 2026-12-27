import Foundation

/// Miles, kilometers, or both for the story. `YearReviewUnits.current` (in
/// `YearReviewAssets.swift`) is the person's choice, else the rest of Moves; a preview or a
/// test can ask for any.
struct YearReviewUnits: Equatable, Sendable {
    var metersPerUnit: Double
    var isMetric: Bool
    /// Every distance in both units, side by side at the same size, this one first.
    var showsBoth = false

    static let miles = YearReviewUnits(metersPerUnit: 1_609.344, isMetric: false)
    static let kilometers = YearReviewUnits(metersPerUnit: 1_000, isMetric: true)

    /// Both units, `first` leading.
    static func both(first: YearReviewUnits) -> YearReviewUnits {
        var units = first
        units.showsBoth = true
        return units
    }

    /// The single units behind this choice, in the order they are shown.
    var parts: [YearReviewUnits] {
        let mine = YearReviewUnits(metersPerUnit: metersPerUnit, isMetric: isMetric)
        guard showsBoth else { return [mine] }
        return [mine, isMetric ? .miles : .kilometers]
    }

    /// "mi" or "km". Empty for both: each number then carries its own unit (see
    /// `YearReviewFormat.distance`), and the sentences close up around the gap.
    var short: String {
        guard !showsBoth else { return "" }
        return (isMetric ? YearReviewCopyKey.unitKm : YearReviewCopyKey.unitMi).text()
    }

    /// "miles" or "kilometers"; "distance" for both.
    var plural: String {
        guard !showsBoth else { return YearReviewCopyKey.unitDistance.text() }
        return (isMetric ? YearReviewCopyKey.unitKilometers : YearReviewCopyKey.unitMiles).text()
    }

    /// The unit's own short name, also when both are shown.
    var ownShort: String { (isMetric ? YearReviewCopyKey.unitKm : YearReviewCopyKey.unitMi).text() }

    func value(_ meters: Double) -> Double {
        max(meters, 0) / metersPerUnit
    }
}

/// What the person picked for the story's distances; the phone's units until they pick.
enum YearReviewUnitsChoice: String, CaseIterable, Identifiable, Sendable {
    case phone
    case imperial
    case metric
    case both

    static let defaultsKey = "YearReviewUnitsChoice"

    var id: String { rawValue }

    static var stored: YearReviewUnitsChoice {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(YearReviewUnitsChoice.init(rawValue:)) ?? .phone
    }

    var units: YearReviewUnits {
        switch self {
        case .phone: return .phone
        case .imperial: return .miles
        case .metric: return .kilometers
        case .both: return .both(first: .phone)
        }
    }

    var title: String {
        switch self {
        case .phone: return YearReviewCopyKey.storyUnitsPhone.text(["unit": YearReviewUnits.phone.ownShort])
        case .imperial: return YearReviewCopyKey.storyUnitsImperial.text()
        case .metric: return YearReviewCopyKey.storyUnitsMetric.text()
        case .both: return YearReviewCopyKey.storyUnitsBoth.text()
        }
    }
}

/// The few number shapes the frames print: "40,783", "4d 5h", "52%", "+16%", "1.6×".
enum YearReviewFormat {
    static let earthCircumferenceMeters = 40_075_017.0
    static let marathonMeters = 42_195.0

    /// A country as a heading or a label: the short name people write ("USA"), so a
    /// marker title is not shrunk to fit "United States".
    static func countryTitle(_ country: YearReviewStats.Country) -> String {
        shortTitles[country.id] ?? country.name
    }

    /// The same from an ISO code alone.
    static func countryTitle(code: String) -> String {
        shortTitles[code] ?? Locale.current.localizedString(forRegionCode: code) ?? code
    }

    /// A country inside a sentence, with "the" where English wants it ("in the US").
    static func countryInSentence(_ country: YearReviewStats.Country) -> String {
        sentenceNames[country.id] ?? country.name
    }

    private static let shortTitles: [String: String] = [
        "US": "USA", "GB": "UK", "AE": "UAE",
    ]

    private static let sentenceNames: [String: String] = [
        "US": "the US", "GB": "the UK", "AE": "the UAE", "NL": "the Netherlands",
        "PH": "the Philippines", "BS": "the Bahamas", "MV": "the Maldives",
        "DO": "the Dominican Republic", "CZ": "Czechia", "CF": "the Central African Republic",
        "GM": "the Gambia", "VA": "Vatican City",
    ]

    private static func formatter(fractionDigits: Int, locale: Locale) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        return formatter
    }

    static func count(_ value: Int, locale: Locale = .autoupdatingCurrent) -> String {
        formatter(fractionDigits: 0, locale: locale).string(from: NSNumber(value: value)) ?? String(value)
    }

    static func decimal(_ value: Double, places: Int, locale: Locale = .autoupdatingCurrent) -> String {
        guard value.isFinite else { return "0" }
        let factor = pow(10.0, Double(max(places, 0)))
        let rounded = (value * factor).rounded() / factor
        return formatter(fractionDigits: places, locale: locale).string(from: NSNumber(value: rounded)) ?? String(rounded)
    }

    /// A distance as a bare number in the story's unit: whole above ten, one decimal below.
    /// With both units it is both, each with its own unit ("848 mi / 1,365 km"), and the
    /// unit beside it (`units.short`) is empty.
    static func distance(_ meters: Double, _ units: YearReviewUnits, locale: Locale = .autoupdatingCurrent) -> String {
        guard units.showsBoth else { return number(meters, units, locale: locale) }
        return distanceParts(meters, units, locale: locale)
            .map { "\($0.number) \($0.unit)" }
            .joined(separator: YearReviewCopyKey.formatUnitsJoiner.text())
    }

    /// A distance written in both units ("848 mi / 1,365 km") taken apart again, so a big
    /// figure can set the two on two lines at the same size. Nil for anything else.
    static func bothParts(_ text: String) -> [(number: String, unit: String)]? {
        let pieces = text.components(separatedBy: YearReviewCopyKey.formatUnitsJoiner.text())
        guard pieces.count == 2 else { return nil }
        var parts: [(number: String, unit: String)] = []
        for piece in pieces {
            guard let space = piece.lastIndex(of: " ") else { return nil }
            parts.append((String(piece[..<space]), String(piece[piece.index(after: space)...])))
        }
        return parts
    }

    /// One number and its unit per unit shown: one, or two for both.
    static func distanceParts(_ meters: Double, _ units: YearReviewUnits,
                              locale: Locale = .autoupdatingCurrent) -> [(number: String, unit: String)] {
        units.parts.map { (number(meters, $0, locale: locale), $0.ownShort) }
    }

    private static func number(_ meters: Double, _ units: YearReviewUnits, locale: Locale) -> String {
        let value = units.value(meters.isFinite ? meters : 0)
        if value >= 9.95 || value == 0 {
            return count(Int(value.rounded()), locale: locale)
        }
        return decimal(value, places: 1, locale: locale)
    }

    /// "4d 5h", "11h", "1h 12m", "45m".
    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else {
            return YearReviewCopyKey.formatDurationMinutes.text(["minutes": "0"])
        }
        let totalMinutes = Int((seconds / 60).rounded())
        let totalHours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if totalHours >= 24 {
            // Round to the hour once days are involved.
            let roundedHours = Int((seconds / 3600).rounded())
            let days = roundedHours / 24
            let hours = roundedHours % 24
            if hours == 0 {
                return YearReviewCopyKey.formatDurationDays.text(["days": count(days)])
            }
            return YearReviewCopyKey.formatDurationDaysHours.text(["days": count(days), "hours": String(hours)])
        }
        if totalHours >= 10 || (totalHours >= 1 && minutes == 0) {
            let hours = Int((seconds / 3600).rounded())
            return YearReviewCopyKey.formatDurationHours.text(["hours": String(hours)])
        }
        if totalHours >= 1 {
            return YearReviewCopyKey.formatDurationHoursMinutes.text(["hours": String(totalHours), "minutes": String(minutes)])
        }
        return YearReviewCopyKey.formatDurationMinutes.text(["minutes": String(totalMinutes)])
    }

    /// "52%" from 0.52. A share above zero never prints as 0%.
    static func percent(_ fraction: Double) -> String {
        guard fraction.isFinite else { return YearReviewCopyKey.formatPercent.text(["value": "0"]) }
        var value = Int((fraction * 100).rounded())
        if value == 0, fraction > 0 { value = 1 }
        return YearReviewCopyKey.formatPercent.text(["value": count(value)])
    }

    /// "+16%" or "−8%" from a change against last year.
    static func signedPercent(_ fraction: Double) -> String {
        guard fraction.isFinite else { return YearReviewCopyKey.formatPercentUp.text(["value": "0"]) }
        let value = Int((abs(fraction) * 100).rounded())
        let key: YearReviewCopyKey = fraction < 0 && value > 0 ? .formatPercentDown : .formatPercentUp
        return key.text(["value": count(value)])
    }

    /// "1.6×"; whole above ten.
    static func times(_ value: Double) -> String {
        let text = value >= 9.95 ? count(Int(value.rounded())) : decimal(value, places: 1)
        return YearReviewCopyKey.formatTimes.text(["value": text])
    }

    /// The clock hour that starts at `hour` (0...23): "6–7 PM", "11 AM–12 PM", or "18–19".
    static func hourRange(startingAt hour: Int, uses12HourClock: Bool = prefers12HourClock,
                          calendar: Calendar = .autoupdatingCurrent) -> String {
        let start = ((hour % 24) + 24) % 24
        let end = (start + 1) % 24
        guard uses12HourClock else {
            return YearReviewCopyKey.formatHourRangePlain.text(["from": String(start), "to": String(end)])
        }
        func twelve(_ value: Int) -> String { String(value % 12 == 0 ? 12 : value % 12) }
        func period(_ value: Int) -> String { value < 12 ? calendar.amSymbol : calendar.pmSymbol }
        if period(start) == period(end) {
            return YearReviewCopyKey.formatHourRangeSamePeriod.text(
                ["from": twelve(start), "to": twelve(end), "period": period(start)])
        }
        return YearReviewCopyKey.formatHourRangeMixedPeriod.text(
            ["from": twelve(start), "fromPeriod": period(start), "to": twelve(end), "toPeriod": period(end)])
    }

    /// A clock face's mark for an hour: "12 AM", "6 AM", "12 PM", "6 PM", or "0", "6", "12", "18".
    static func hourLabel(_ hour: Int, uses12HourClock: Bool = prefers12HourClock,
                          calendar: Calendar = .autoupdatingCurrent) -> String {
        let value = ((hour % 24) + 24) % 24
        guard uses12HourClock else { return String(value) }
        let twelve = value % 12 == 0 ? 12 : value % 12
        return "\(twelve) \(value < 12 ? calendar.amSymbol : calendar.pmSymbol)"
    }

    static var prefers12HourClock: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: Locale.autoupdatingCurrent) ?? ""
        return format.contains("a")
    }

    private static func symbols(_ list: [String]?, _ index: Int, count: Int) -> String {
        guard let list, list.count == count else { return "" }
        return list[((index % count) + count) % count]
    }

    private static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale.autoupdatingCurrent
        return calendar
    }

    /// `index` 0 is January.
    static func monthName(_ index: Int) -> String { symbols(gregorian.standaloneMonthSymbols, index, count: 12) }
    static func monthShort(_ index: Int) -> String { symbols(gregorian.shortStandaloneMonthSymbols, index, count: 12) }
    static func monthInitial(_ index: Int) -> String { symbols(gregorian.veryShortStandaloneMonthSymbols, index, count: 12) }

    /// `index` 0 is Sunday, as in `YearReviewStats.Rhythm.weekdayShares`.
    static func weekdayName(_ index: Int) -> String { symbols(gregorian.standaloneWeekdaySymbols, index, count: 7) }
    static func weekdayInitial(_ index: Int) -> String { symbols(gregorian.veryShortStandaloneWeekdaySymbols, index, count: 7) }

    /// "Apr 2".
    static func dayAndMonth(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: date)
    }

    static func earthLaps(_ meters: Double) -> Double {
        max(meters, 0) / earthCircumferenceMeters
    }

    /// Great-circle distance between two endpoints.
    static func meters(from: YearReviewStats.Endpoint, to: YearReviewStats.Endpoint) -> Double {
        let radius = 6_371_008.8
        let lat1 = from.latitude * Double.pi / 180
        let lat2 = to.latitude * Double.pi / 180
        let dLat = lat2 - lat1
        let dLon = (to.longitude - from.longitude) * Double.pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * radius * asin(min(1, a.squareRoot()))
    }

    /// Rounds a rough distance for "~8,000 mi each way": two significant figures.
    static func roundDistance(_ meters: Double, _ units: YearReviewUnits) -> String {
        guard !units.showsBoth else {
            return units.parts.map { "\(roundDistance(meters, $0)) \($0.ownShort)" }
                .joined(separator: YearReviewCopyKey.formatUnitsJoiner.text())
        }
        let value = units.value(meters)
        guard value >= 100 else { return count(Int(value.rounded())) }
        let magnitude = pow(10.0, (log10(value)).rounded(.down) - 1)
        return count(Int((value / magnitude).rounded() * magnitude))
    }
}
