import Foundation

/// Miles or kilometers for the story. `YearReviewUnits.current` (in `YearReviewAssets.swift`)
/// follows the rest of Moves; a preview or a test can ask for either.
struct YearReviewUnits: Equatable, Sendable {
    var metersPerUnit: Double
    var isMetric: Bool

    static let miles = YearReviewUnits(metersPerUnit: 1_609.344, isMetric: false)
    static let kilometers = YearReviewUnits(metersPerUnit: 1_000, isMetric: true)

    /// "mi" or "km".
    var short: String { (isMetric ? YearReviewCopyKey.unitKm : YearReviewCopyKey.unitMi).text() }
    /// "miles" or "kilometers".
    var plural: String { (isMetric ? YearReviewCopyKey.unitKilometers : YearReviewCopyKey.unitMiles).text() }

    func value(_ meters: Double) -> Double {
        max(meters, 0) / metersPerUnit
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
    static func distance(_ meters: Double, _ units: YearReviewUnits, locale: Locale = .autoupdatingCurrent) -> String {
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
        let value = units.value(meters)
        guard value >= 100 else { return count(Int(value.rounded())) }
        let magnitude = pow(10.0, (log10(value)).rounded(.down) - 1)
        return count(Int((value / magnitude).rounded() * magnitude))
    }
}
