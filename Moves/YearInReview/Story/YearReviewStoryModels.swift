import CoreGraphics
import Foundation

// What each frame shows, worked out from `YearReviewStats` as plain values: which layout,
// which sentence, how many rows. The views only place and paint what these hand them, so
// the choices that depend on the data can be read (and tested) in one place.

extension YearReviewStats {
    /// Qualifying cities, most hours first.
    var storyCities: [City] {
        // Ranked by the days the frames print beside each name, so the order reads true.
        qualifyingCities.sorted {
            if $0.days != $1.days { return $0.days > $1.days }
            if $0.hours != $1.hours { return $0.hours > $1.hours }
            return $0.name < $1.name
        }
    }

    func storyCountry(_ code: String) -> Country? {
        countries.first { $0.id == code }
    }

    func storyRegion(of city: City) -> String {
        storyCountry(city.countryCode)?.region ?? "Other"
    }

    func storyMeters(ofMode id: String) -> Double {
        modes.filter { $0.id == id }.reduce(0) { $0 + $1.meters }
    }

    var storyFootMeters: Double {
        storyMeters(ofMode: "walking") + storyMeters(ofMode: "running")
    }

    /// January is 0. Nil when no month has ground travel.
    var storyPeakMonth: Int? {
        guard let best = monthlyGroundMeters.indices.max(by: { monthlyGroundMeters[$0] < monthlyGroundMeters[$1] }),
              monthlyGroundMeters[best] > 0 else { return nil }
        return best
    }

    /// Days of the year the shares are measured against (the year so far while it runs).
    var storyDaysInYear: Int {
        for country in countries where country.shareOfYear > 0.0001 && country.days > 0 {
            let days = Int((Double(country.days) / country.shareOfYear).rounded())
            if days >= 1 && days <= 366 { return days }
        }
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        return leap ? 366 : 365
    }

    var storyHasFlights: Bool {
        air.meters > 0 && !air.flights.isEmpty
    }
}

/// The name of a region as the frames print it.
enum YearReviewRegionName {
    static func text(_ region: String) -> String {
        let key = "region." + region.replacingOccurrences(of: " ", with: "")
        guard let known = YearReviewCopyKey(rawValue: key) else { return region }
        return known.text()
    }
}

// MARK: - Flights

/// One line on a map: every flight between the same two places, either way, drawn once.
struct YearReviewRouteLine: Identifiable, Equatable {
    var id: String
    var from: YearReviewStats.Endpoint
    var to: YearReviewStats.Endpoint
    var count: Int
    var isTop: Bool

    static let maximumLines = 14

    static func key(_ endpoint: YearReviewStats.Endpoint) -> String {
        (endpoint.code ?? endpoint.name).lowercased()
    }

    static func pairKey(_ a: YearReviewStats.Endpoint, _ b: YearReviewStats.Endpoint) -> String {
        let first = key(a)
        let second = key(b)
        return first < second ? first + "|" + second : second + "|" + first
    }

    /// Miles flown on this route in the year.
    var meters: Double {
        YearReviewFormat.meters(from: from, to: to) * Double(count)
    }

    /// Unique routes, most flown first. The route with the most miles flown on it is
    /// marked as the year's main line: on a map, a weekly hop beside one long-haul route
    /// home is not the story.
    static func lines(for stats: YearReviewStats) -> [YearReviewRouteLine] {
        var order: [String] = []
        var byKey: [String: YearReviewRouteLine] = [:]
        for flight in stats.air.flights {
            let key = pairKey(flight.from, flight.to)
            guard self.key(flight.from) != self.key(flight.to) else { continue }
            if var line = byKey[key] {
                line.count += 1
                byKey[key] = line
            } else {
                order.append(key)
                byKey[key] = YearReviewRouteLine(id: key, from: flight.from, to: flight.to, count: 1, isTop: false)
            }
        }
        var lines = order.compactMap { byKey[$0] }
        let topKey = lines.max { $0.meters < $1.meters }?.id
        for index in lines.indices where lines[index].id == topKey {
            lines[index].isTop = true
        }
        // Stable: ties keep the order the flights were taken in.
        let ranked = lines.enumerated().sorted { left, right in
            if left.element.isTop != right.element.isTop { return left.element.isTop }
            if left.element.count != right.element.count { return left.element.count > right.element.count }
            return left.offset < right.offset
        }
        return Array(ranked.map(\.element).prefix(maximumLines))
    }

    static func label(_ endpoint: YearReviewStats.Endpoint) -> String {
        endpoint.code ?? endpoint.name
    }
}

// MARK: - Cover

struct YearReviewCoverModel {
    struct Stat: Identifiable {
        var id: String
        var icon: YearReviewIconName
        var iconHex: UInt32
        var number: String
        var unit: String
        var label: String
    }

    var stampNumber: String
    var stampCaption: String
    var stampShowsPlane: Bool
    var postmarkTop: String
    var postmarkBottom: String
    var callout: String
    var stats: [Stat]
    var routeNote: (line1: String, line2: String)?

    init(stats: YearReviewStats, units: YearReviewUnits) {
        let year = String(stats.year)
        let hasFlights = stats.storyHasFlights
        stampShowsPlane = hasFlights
        stampNumber = YearReviewFormat.distance(hasFlights ? stats.air.meters : stats.groundMeters, units)
        stampCaption = (hasFlights ? YearReviewCopyKey.coverStampAir : YearReviewCopyKey.coverStampGround)
            .text(["unitPlural": units.plural, "year": year])

        if let route = stats.air.topRoute, hasFlights {
            // Airport codes fit a postmark; full names do not.
            if let from = route.from.code, let to = route.to.code {
                postmarkTop = YearReviewCopyKey.coverPostmarkRoute.text(["from": from, "to": to])
            } else {
                postmarkTop = YearReviewCopyKey.coverPostmarkFallback.text()
            }
            // The note sits on the map's main line, which is the route with the most miles.
            let hero = YearReviewRouteLine.lines(for: stats).first(where: \.isTop)
            let each = hero.map { YearReviewFormat.meters(from: $0.from, to: $0.to) }
                ?? YearReviewFormat.meters(from: route.from, to: route.to)
            routeNote = (
                YearReviewCopyKey.coverRouteLine1.text(),
                YearReviewCopyKey.coverRouteLine2.text(["distance": YearReviewFormat.roundDistance(each, units), "unit": units.short])
            )
        } else {
            postmarkTop = YearReviewCopyKey.coverPostmarkFallback.text()
            routeNote = nil
        }
        postmarkBottom = year

        var parts: [String] = []
        let countryCount = stats.countries.count
        let cityCount = stats.qualifyingCities.count
        if countryCount > 0 {
            parts.append(YearReviewCopyKey.coverCalloutCountriesOne.counted(countryCount, ["count": YearReviewFormat.count(countryCount)]))
        }
        if cityCount > 0 {
            parts.append(YearReviewCopyKey.coverCalloutCitiesOne.counted(cityCount, ["count": YearReviewFormat.count(cityCount)]))
        }
        let laps = YearReviewFormat.earthLaps(stats.totalMeters)
        if laps >= 0.5 {
            parts.append(YearReviewCopyKey.coverCalloutPlanet.text(["times": YearReviewFormat.times(laps)]))
        } else {
            parts.append(YearReviewCopyKey.coverCalloutDistance.text(
                ["distance": YearReviewFormat.distance(stats.totalMeters, units), "unit": units.short]))
        }
        callout = parts.joined(separator: YearReviewCopyKey.formatListSeparator.text())

        var strip: [Stat] = []
        strip.append(Stat(
            id: "active", icon: .calendar, iconHex: YearReviewPalette.ink,
            number: YearReviewFormat.count(stats.activeDays), unit: "",
            label: YearReviewCopyKey.coverStatActiveDaysOne.counted(stats.activeDays)))
        strip.append(Stat(
            id: "ground", icon: .route, iconHex: YearReviewPalette.ink,
            number: YearReviewFormat.distance(stats.groundMeters, units), unit: units.short,
            label: YearReviewCopyKey.coverStatGround.text()))
        if hasFlights {
            strip.append(Stat(
                id: "air", icon: .plane, iconHex: YearReviewPalette.penBlue,
                number: YearReviewFormat.distance(stats.air.meters, units), unit: units.short,
                label: YearReviewCopyKey.coverStatAir.text()))
        }
        let walking = stats.storyMeters(ofMode: "walking")
        let running = stats.storyMeters(ofMode: "running")
        if walking + running > 0 {
            let label: YearReviewCopyKey = running <= 0 ? .coverStatWalking : (walking <= 0 ? .coverStatRunning : .coverStatFoot)
            strip.append(Stat(
                id: "foot", icon: running > walking ? .run : .walk, iconHex: YearReviewPalette.green,
                number: YearReviewFormat.distance(walking + running, units), unit: units.short,
                label: label.text()))
        }
        if stats.longestStreakDays > 0 {
            strip.append(Stat(
                id: "streak", icon: .flame, iconHex: YearReviewPalette.orangeRed,
                number: YearReviewFormat.count(stats.longestStreakDays), unit: "",
                label: YearReviewCopyKey.coverStatStreakOne.counted(stats.longestStreakDays)))
        }
        strip.append(Stat(
            id: "cities", icon: .pin, iconHex: YearReviewPalette.deepRed,
            number: YearReviewFormat.count(cityCount), unit: "",
            label: YearReviewCopyKey.coverStatCitiesOne.counted(cityCount)))
        strip.append(Stat(
            id: "countries", icon: .globe, iconHex: YearReviewPalette.penBlue,
            number: YearReviewFormat.count(countryCount), unit: "",
            label: YearReviewCopyKey.coverStatCountriesOne.counted(countryCount)))
        self.stats = Array(strip.prefix(4))
    }

    static func cityDays(_ city: YearReviewStats.City) -> String {
        YearReviewCopyKey.coverCityDaysOne.counted(city.days, ["days": YearReviewFormat.count(city.days)])
    }
}

// MARK: - Countries

struct YearReviewCountriesModel {
    enum Layout: Equatable {
        case empty
        case single
        case versus
    }

    struct Card: Identifiable {
        var id: String
        var index: Int
        var country: YearReviewStats.Country
        var days: String
        var daysWord: String
        var cities: String
        var citiesWord: String
        var share: String
        var cityLines: [String]
        var highlightsShare: Bool
        var highlightsCities: Bool
        /// The top city in this country, for choosing a doodle.
        var topCityName: String?
    }

    struct Segment: Identifiable {
        enum Kind: Equatable {
            case country(index: Int)
            case others
            case rest
        }

        var id: String
        var kind: Kind
        /// Share of the bar's width, 0...1.
        var share: Double
        var label: String
        var shortLabel: String
    }

    struct Stamp: Identifiable {
        var id: String
        /// Set for a country stamp; nil for a city stamp.
        var countryCode: String?
        var hex: UInt32
        var days: String
        var name: String
    }

    var layout: Layout
    var cards: [Card]
    var noteLine1: String
    var noteLine2: String
    var takeaway: String
    var barTitle: String
    var segments: [Segment]
    var barCaption: String?
    var stampsTitle: String
    var stamps: [Stamp]
    var moreStamps: String?
    var postmarkTop: String
    var showsPho: Bool

    static let maximumStamps = 6

    init(stats: YearReviewStats) {
        let countries = stats.countries
        let cities = stats.storyCities
        layout = countries.isEmpty ? .empty : (countries.count == 1 ? .single : .versus)

        func card(_ index: Int, rival: YearReviewStats.Country?) -> Card {
            let country = countries[index]
            let own = cities.filter { $0.countryCode == country.id }
            let pairs = own.prefix(4).map {
                YearReviewCopyKey.formatCityDays.text(["city": $0.name, "days": YearReviewFormat.count($0.days)])
            }
            let separator = YearReviewCopyKey.formatListSeparator.text()
            var lines: [String] = []
            var start = 0
            while start < pairs.count {
                lines.append(pairs[start..<min(start + 2, pairs.count)].joined(separator: separator))
                start += 2
            }
            return Card(
                id: country.id,
                index: index,
                country: country,
                days: YearReviewFormat.count(country.days),
                daysWord: YearReviewCopyKey.countriesDaysOne.counted(country.days),
                cities: YearReviewFormat.count(country.cityCount),
                citiesWord: YearReviewCopyKey.countriesCitiesOne.counted(country.cityCount),
                share: YearReviewFormat.percent(country.shareOfYear),
                cityLines: lines,
                highlightsShare: rival.map { country.days > $0.days } ?? true,
                highlightsCities: rival.map { country.cityCount > $0.cityCount } ?? false,
                topCityName: own.first?.name
            )
        }

        switch layout {
        case .empty:
            cards = []
        case .single:
            cards = [card(0, rival: nil)]
        case .versus:
            cards = [card(0, rival: countries[1]), card(1, rival: countries[0])]
        }

        noteLine1 = YearReviewCopyKey.countriesNoteLine1One.counted(countries.count, ["count": YearReviewFormat.count(countries.count)])
        if countries.count > 1, let first = countries.first {
            noteLine2 = YearReviewCopyKey.countriesNoteLine2Many.text(["country": YearReviewFormat.countryTitle(first)])
        } else {
            noteLine2 = YearReviewCopyKey.countriesNoteLine2Single.text()
        }

        if countries.count >= 2 {
            let first = countries[0]
            let second = countries[1]
            let names = ["first": YearReviewFormat.countryInSentence(first), "second": YearReviewFormat.countryInSentence(second)]
            if second.cityCount > first.cityCount {
                takeaway = YearReviewCopyKey.countriesTakeawayMoreTimeMoreCities.text(names)
            } else if second.cityCount == first.cityCount {
                takeaway = YearReviewCopyKey.countriesTakeawayMoreTimeSameCities.text(names)
            } else {
                // The country opens this one, so "the US" becomes "The US".
                let opening = YearReviewCopyKey.countriesTakeawayLeadsBoth.text(names)
                takeaway = opening.prefix(1).uppercased() + opening.dropFirst()
            }
        } else if let only = countries.first {
            takeaway = YearReviewCopyKey.countriesTakeawaySingleOne.counted(
                only.days, ["days": YearReviewFormat.count(only.days), "country": YearReviewFormat.countryInSentence(only)])
        } else {
            takeaway = YearReviewCopyKey.countriesEmpty.text()
        }

        // The year bar: the top two by name, the others as one piece, the rest hatched.
        let yearDays = stats.storyDaysInYear
        barTitle = YearReviewCopyKey.countriesBarTitle.text(["days": YearReviewFormat.count(yearDays)])
        let named = Array(countries.prefix(2))
        let others = Array(countries.dropFirst(2))
        let namedDays = named.reduce(0) { $0 + $1.days }
        let otherDays = others.reduce(0) { $0 + $1.days }
        // A day in two countries counts for both, so the pieces can outrun the year.
        let total = max(yearDays, namedDays + otherDays, 1)
        let restDays = total - namedDays - otherDays
        var pieces: [Segment] = []
        for (index, country) in named.enumerated() where country.days > 0 {
            pieces.append(Segment(
                id: country.id,
                kind: .country(index: index),
                share: Double(country.days) / Double(total),
                label: YearReviewCopyKey.countriesBarSegment.text(["country": YearReviewFormat.countryTitle(country), "days": YearReviewFormat.count(country.days)]),
                shortLabel: YearReviewFormat.count(country.days)))
        }
        if otherDays > 0 {
            pieces.append(Segment(id: "others", kind: .others, share: Double(otherDays) / Double(total), label: "", shortLabel: ""))
        }
        if restDays > 0 {
            pieces.append(Segment(id: "rest", kind: .rest, share: Double(restDays) / Double(total), label: "", shortLabel: ""))
        }
        segments = pieces
        let otherCount = ["count": YearReviewFormat.count(others.count)]
        if otherDays > 0, restDays > 0 {
            barCaption = YearReviewCopyKey.countriesBarCaptionOthersOne.counted(others.count, otherCount)
        } else if otherDays > 0 {
            barCaption = YearReviewCopyKey.countriesBarCaptionOthersOnlyOne.counted(others.count, otherCount)
        } else if restDays > 0 {
            barCaption = YearReviewCopyKey.countriesBarCaptionRest.text()
        } else {
            barCaption = nil
        }

        // Stamps: the other countries, or with two or fewer countries the longest stays.
        func daysText(_ days: Int) -> String {
            YearReviewCopyKey.countriesStampDaysOne.counted(days, ["days": YearReviewFormat.count(days)])
        }
        // Every country the year touched gets a stamp, a layover included: the counted ones
        // with their days, then the ones passed through with their hours or "Transit".
        var entries: [(code: String, name: String, label: String, region: String)] = others.map {
            ($0.id, $0.name, daysText($0.days), $0.region)
        }
        for transit in stats.transitCountries {
            let hours = Int(transit.hours.rounded())
            let label = hours >= 1
                ? YearReviewCopyKey.countriesStampHoursOne.counted(hours, ["hours": YearReviewFormat.count(hours)])
                : YearReviewCopyKey.countriesStampTransit.text()
            entries.append((transit.id, transit.name, label, YearReviewRegions.region(forCountryCode: transit.id)))
        }
        if !entries.isEmpty {
            stampsTitle = YearReviewCopyKey.countriesStampsTitle.text()
            let shown = entries.count > Self.maximumStamps ? Self.maximumStamps - 1 : entries.count
            stamps = entries.prefix(shown).enumerated().map { offset, entry in
                Stamp(id: entry.code, countryCode: entry.code, hex: YearReviewPalette.countryColor(at: offset + 2),
                      days: entry.label, name: entry.name)
            }
            let hidden = entries.count - shown
            moreStamps = hidden > 0 ? YearReviewCopyKey.countriesStampsMore.text(["count": YearReviewFormat.count(hidden)]) : nil
            postmarkTop = YearReviewRegionName.text(entries[0].region)
        } else {
            stampsTitle = cities.isEmpty ? "" : YearReviewCopyKey.countriesStampsCities.text()
            stamps = cities.prefix(5).enumerated().map { offset, city in
                Stamp(id: city.id, countryCode: nil, hex: YearReviewPalette.countryColor(at: offset + 2),
                      days: daysText(city.days), name: city.name)
            }
            moreStamps = nil
            postmarkTop = countries.first.map { YearReviewRegionName.text($0.region) } ?? ""
        }
        showsPho = countries.contains { $0.id == "VN" }
    }
}

// MARK: - Cities

struct YearReviewCitiesModel {
    struct Group: Identifiable {
        var id: String
        /// The region drawn on this group's map.
        var mapTitle: String
        var mapCities: [YearReviewStats.City]
        /// Every city counted in this group's dot grid.
        var gridCities: [YearReviewStats.City]
        var count: String
        var heading: String
        var hex: UInt32
    }

    struct LegendItem: Identifiable {
        var id: String
        var hex: UInt32
        var text: String
    }

    var total: String
    var totalDigits: Int
    var titleWord: String
    var subtitle: String
    var groups: [Group]
    var legendRows: [[LegendItem]]
    var footer: String
    var emptyTitle: String
    var emptyNote: String

    var isEmpty: Bool { groups.isEmpty }

    static let groupHexes: [UInt32] = [YearReviewPalette.purple, YearReviewPalette.rust]

    init(stats: YearReviewStats) {
        let cities = stats.storyCities
        let hours = YearReviewFormat.count(Int((YearReviewRules.minimumCityStay / 3600).rounded()))
        total = YearReviewFormat.count(cities.count)
        totalDigits = String(cities.count).count
        titleWord = YearReviewCopyKey.citiesTitleOne.counted(cities.count)
        subtitle = YearReviewCopyKey.citiesSubtitle.text(["hours": hours])
        emptyTitle = YearReviewCopyKey.citiesEmptyTitle.text(["hours": hours])
        emptyNote = YearReviewCopyKey.citiesEmptyNote.text(["hours": hours])

        // Regions, the one with the most cities first.
        var regionOrder: [String] = []
        var byRegion: [String: [YearReviewStats.City]] = [:]
        for city in cities {
            let region = stats.storyRegion(of: city)
            if byRegion[region] == nil { regionOrder.append(region) }
            byRegion[region, default: []].append(city)
        }
        let ranked = regionOrder.enumerated().sorted { left, right in
            let leftCount = byRegion[left.element]?.count ?? 0
            let rightCount = byRegion[right.element]?.count ?? 0
            return leftCount == rightCount ? left.offset < right.offset : leftCount > rightCount
        }.map(\.element)

        // Each list runs from the most days to the fewest.
        func byCountry(_ list: [YearReviewStats.City]) -> [YearReviewStats.City] {
            list.enumerated().sorted { left, right in
                if left.element.days != right.element.days { return left.element.days > right.element.days }
                if left.element.hours != right.element.hours { return left.element.hours > right.element.hours }
                return left.offset < right.offset
            }.map(\.element)
        }

        var built: [Group] = []
        if let first = ranked.first, let firstCities = byRegion[first] {
            let name = YearReviewRegionName.text(first)
            built.append(Group(
                id: first, mapTitle: name, mapCities: firstCities, gridCities: byCountry(firstCities),
                count: YearReviewFormat.count(firstCities.count),
                heading: YearReviewCopyKey.citiesGridInRegion.text(["region": name]),
                hex: Self.groupHexes[0]))
        }
        if ranked.count >= 2, let secondCities = byRegion[ranked[1]] {
            let name = YearReviewRegionName.text(ranked[1])
            let rest = ranked.dropFirst().flatMap { byRegion[$0] ?? [] }
            let heading = ranked.count == 2
                ? YearReviewCopyKey.citiesGridInRegion.text(["region": name])
                : YearReviewCopyKey.citiesGridElsewhere.text()
            built.append(Group(
                id: ranked[1], mapTitle: name, mapCities: secondCities, gridCities: byCountry(rest),
                count: YearReviewFormat.count(rest.count), heading: heading, hex: Self.groupHexes[1]))
        }
        groups = built

        // Legend: countries with a city on the page, in the year's order, two rows at most.
        var items: [LegendItem] = []
        for country in stats.countries {
            let count = cities.filter { $0.countryCode == country.id }.count
            guard count > 0 else { continue }
            items.append(LegendItem(
                id: country.id,
                hex: YearReviewPalette.countryColor(for: country.id, in: stats),
                text: YearReviewCopyKey.citiesLegendItem.text(["country": YearReviewFormat.countryTitle(country), "count": YearReviewFormat.count(count)])))
        }
        legendRows = Self.wrap(items, rowWidth: 960, rows: 2)

        if let top = cities.first {
            footer = YearReviewCopyKey.citiesFooterOne.counted(top.days, ["city": top.name, "days": YearReviewFormat.count(top.days)])
        } else {
            footer = ""
        }
    }

    /// Fills rows left to right by estimated width; what does not fit becomes "+N more".
    static func wrap(_ items: [LegendItem], rowWidth: CGFloat, rows: Int) -> [[LegendItem]] {
        func width(_ item: LegendItem) -> CGFloat { 34 + CGFloat(item.text.count) * 14.5 + 26 }
        var result: [[LegendItem]] = [[]]
        var used: CGFloat = 0
        var placed = 0
        for item in items {
            let needed = width(item)
            if used + needed > rowWidth, !(result.last?.isEmpty ?? true) {
                if result.count == rows { break }
                result.append([])
                used = 0
            }
            result[result.count - 1].append(item)
            used += needed
            placed += 1
        }
        let hidden = items.count - placed
        if hidden > 0 {
            // Make room for the note by giving up the last item if the row is full.
            let more = { (count: Int) in
                LegendItem(id: "more", hex: 0x9A8E7E, text: YearReviewCopyKey.citiesLegendMore.text(["count": YearReviewFormat.count(count)]))
            }
            var extra = hidden
            if used + width(more(extra)) > rowWidth, let last = result.last, last.count > 1 {
                result[result.count - 1].removeLast()
                extra += 1
            }
            result[result.count - 1].append(more(extra))
        }
        return result.filter { !$0.isEmpty }
    }

    /// The dot size that fits `count` dots into a box, as the mockup's 7-across grid did
    /// for up to 42.
    static func gridMetrics(count: Int, width: CGFloat, height: CGFloat) -> (columns: Int, dot: CGFloat, gap: CGFloat) {
        // As few across as fit them all, so a year of twenty cities fills the space with
        // bigger dots instead of leaving a gap under four short rows.
        var columns = 4
        while columns < 40 {
            let pitch = width / CGFloat(columns)
            let rows = Int((height / pitch).rounded(.down))
            if columns * max(rows, 1) >= count { break }
            columns += 1
        }
        let pitch = width / CGFloat(columns)
        let dot = pitch * 0.79
        return (columns, dot, pitch - dot)
    }
}

// MARK: - Getting around

struct YearReviewTransportModel {
    struct PassStat: Identifiable {
        var id: String
        var label: String
        var value: String
        var hex: UInt32
    }

    struct Row: Identifiable {
        enum Kind: Equatable {
            case mode
            case other
            case unidentified
        }

        var id: String
        var kind: Kind
        var modeID: String
        var symbol: String
        var name: String
        var time: String
        var meters: Double
        var value: String
        var hex: UInt32
        /// Bar length against the longest row, 0...1.
        var share: Double
    }

    enum Flourish: Equatable {
        case marathons
        case biggestMonth
        case activeDays
    }

    // Pass
    var isBoardingPass: Bool
    var passHeader: String
    var passLabel: String
    var passNumber: String
    var passStats: [PassStat]
    var seat: String
    var stubTitle: String
    var stubIsRoute: Bool
    var stubFrom: String
    var stubTo: String
    var stubLabel: String
    /// Nil on the ground pass.
    var isConfirmed: Bool?
    var stampText: String
    var airShareNote: String?

    // Notebook
    var groundTitle: String
    var groundNumber: String
    var groundDelta: String?
    var rows: [Row]
    var footnote: String?

    // Sticky note
    var stickyIsSteps: Bool
    var stickyNumber: String
    var stickyLabel: String
    var stickySince: String?

    // Medal
    var flourish: Flourish
    var medalNumber: String
    var medalCaption: String
    var medalLines: [String]

    static let maximumRows = 6
    /// Unidentified distance gets its own row above this share of ground distance.
    static let unidentifiedThreshold = 0.03

    init(stats: YearReviewStats, units: YearReviewUnits) {
        let year = String(stats.year)
        let hasFlights = stats.storyHasFlights
        isBoardingPass = hasFlights
        seat = YearReviewCopyKey.transportPassSeat.text(["year": year])

        if hasFlights {
            passHeader = YearReviewCopyKey.transportPassHeader.text(["year": year])
            passLabel = YearReviewCopyKey.transportPassDistance.text(["unitPlural": units.plural])
            passNumber = YearReviewFormat.distance(stats.air.meters, units)
            var list: [PassStat] = [
                PassStat(id: "aloft", label: YearReviewCopyKey.transportPassTimeAloft.text(),
                         value: YearReviewFormat.duration(stats.air.seconds), hex: YearReviewPalette.ink),
                PassStat(id: "earth", label: YearReviewCopyKey.transportPassAroundEarth.text(),
                         value: YearReviewFormat.times(YearReviewFormat.earthLaps(stats.air.meters)), hex: YearReviewPalette.ink)
            ]
            if let delta = stats.air.deltaFraction {
                list.append(PassStat(
                    id: "delta", label: YearReviewCopyKey.transportPassVersus.text(["year": String(stats.year - 1)]),
                    value: YearReviewFormat.signedPercent(delta),
                    hex: delta < 0 ? YearReviewPalette.penRed : YearReviewPalette.goodGreen))
            }
            passStats = list
            if let route = stats.air.topRoute {
                stubIsRoute = true
                stubFrom = YearReviewRouteLine.label(route.from)
                stubTo = YearReviewRouteLine.label(route.to)
                stubTitle = ""
                stubLabel = YearReviewCopyKey.transportPassTopRoute.text()
            } else {
                stubIsRoute = false
                stubFrom = ""
                stubTo = ""
                let count = stats.air.flights.count
                stubTitle = YearReviewFormat.count(count) + " " + YearReviewCopyKey.transportPassFlightsOne.counted(count)
                stubLabel = YearReviewCopyKey.transportPassFlightsLabel.text()
            }
            isConfirmed = stats.air.isConfirmed
            stampText = (stats.air.isConfirmed ? YearReviewCopyKey.transportPassConfirmed : YearReviewCopyKey.transportPassEstimated).text()
            let total = stats.totalMeters
            airShareNote = total > 0
                ? (units.showsBoth ? YearReviewCopyKey.transportNoteAirShareBoth : YearReviewCopyKey.transportNoteAirShare).text(
                    ["percent": YearReviewFormat.percent(stats.air.meters / total), "unitPlural": units.plural])
                : nil
        } else {
            passHeader = YearReviewCopyKey.transportGroundPassHeader.text(["year": year])
            passLabel = YearReviewCopyKey.transportGroundPassDistance.text(["unitPlural": units.plural])
            passNumber = YearReviewFormat.distance(stats.groundMeters, units)
            passStats = [
                PassStat(id: "time", label: YearReviewCopyKey.transportGroundPassTime.text(),
                         value: YearReviewFormat.duration(stats.groundSeconds), hex: YearReviewPalette.ink),
                PassStat(id: "days", label: YearReviewCopyKey.transportGroundPassActiveDays.text(),
                         value: YearReviewFormat.count(stats.activeDays), hex: YearReviewPalette.ink)
            ]
            stubIsRoute = false
            stubFrom = ""
            stubTo = ""
            stubTitle = YearReviewCopyKey.transportGroundPassStubTitle.text()
            stubLabel = YearReviewCopyKey.transportGroundPassStubLabel.text()
            isConfirmed = nil
            stampText = ""
            airShareNote = nil
        }

        groundTitle = YearReviewCopyKey.transportGroundTitle.text()
        groundNumber = YearReviewFormat.distance(stats.groundMeters, units)
        groundDelta = stats.groundDeltaFraction.map { YearReviewFormat.signedPercent($0) }

        // Rows: the biggest ways of travel, the small ones merged, the unknown shown as itself.
        let known = stats.modes.filter { $0.id != "unknown" && $0.meters > 0 }.sorted { $0.meters > $1.meters }
        let showsUnidentified = stats.groundMeters > 0
            && stats.unidentifiedMeters / stats.groundMeters > Self.unidentifiedThreshold
        let room = Self.maximumRows - (showsUnidentified ? 1 : 0)
        let shownCount = known.count > room ? room - 1 : known.count
        let shown = Array(known.prefix(shownCount))
        let merged = Array(known.dropFirst(shownCount))

        var list: [Row] = shown.map { mode in
            Row(id: mode.id, kind: .mode, modeID: mode.id, symbol: mode.symbol, name: mode.label,
                time: YearReviewFormat.duration(mode.seconds), meters: mode.meters,
                value: YearReviewFormat.distance(mode.meters, units),
                hex: YearReviewPalette.modeColor(mode.id), share: 0)
        }
        var note: String?
        if !merged.isEmpty {
            let meters = merged.reduce(0) { $0 + $1.meters }
            let seconds = merged.reduce(0) { $0 + $1.seconds }
            list.append(Row(
                id: "other", kind: .other, modeID: "other", symbol: "", name: YearReviewCopyKey.transportOtherLabel.text(),
                time: YearReviewFormat.duration(seconds), meters: meters,
                value: YearReviewFormat.distance(meters, units), hex: 0x9A8E7E, share: 0))
            let names = merged.prefix(4).map { $0.label.lowercased() }.joined(separator: ", ")
            note = YearReviewCopyKey.transportNoteOther.text(["names": names])
        }
        if showsUnidentified {
            list.append(Row(
                id: "unidentified", kind: .unidentified, modeID: "unknown", symbol: "",
                name: YearReviewCopyKey.transportUnidentifiedLabel.text(),
                time: YearReviewFormat.duration(stats.unidentifiedSeconds), meters: stats.unidentifiedMeters,
                value: YearReviewFormat.distance(stats.unidentifiedMeters, units), hex: 0x9A8E7E, share: 0))
            // The honest note wins the one line there is room for.
            note = YearReviewCopyKey.transportNoteUnidentified.text()
        }
        let longest = list.map(\.meters).max() ?? 0
        for index in list.indices {
            list[index].share = longest > 0 ? list[index].meters / longest : 0
        }
        rows = list
        footnote = note

        if let steps = stats.steps {
            stickyIsSteps = true
            stickyNumber = YearReviewFormat.count(steps.count)
            stickyLabel = steps.walkingMeters > 0
                ? YearReviewCopyKey.transportStepsLabel.text(
                    ["distance": YearReviewFormat.distance(steps.walkingMeters, units), "unit": units.short])
                : YearReviewCopyKey.transportStepsLabelNoDistance.text()
            stickySince = steps.since.map { YearReviewCopyKey.transportStepsSince.text(["date": YearReviewFormat.dayAndMonth($0)]) }
        } else {
            stickyIsSteps = false
            stickyNumber = YearReviewFormat.duration(stats.groundSeconds)
            stickyLabel = YearReviewCopyKey.transportMovingLabel.text()
            stickySince = nil
        }

        let running = stats.storyMeters(ofMode: "running")
        if running >= YearReviewFormat.marathonMeters {
            flourish = .marathons
            let count = running / YearReviewFormat.marathonMeters
            medalNumber = YearReviewFormat.decimal(count, places: 1)
            medalCaption = YearReviewCopyKey.transportMedalMarathons.text()
            medalLines = [
                YearReviewCopyKey.transportMedalMarathonsLine1.text(
                    ["distance": YearReviewFormat.distance(running, units), "unit": units.short]),
                YearReviewCopyKey.transportMedalMarathonsLine2.text(["count": YearReviewFormat.decimal(count, places: 1)])
            ]
        } else if let month = stats.storyPeakMonth {
            flourish = .biggestMonth
            medalNumber = YearReviewFormat.monthShort(month).uppercased()
            medalCaption = YearReviewCopyKey.transportMedalMonth.text()
            medalLines = [
                YearReviewCopyKey.transportMedalMonthLine1.text(["month": YearReviewFormat.monthName(month)]),
                YearReviewCopyKey.transportMedalMonthLine2.text(
                    ["distance": YearReviewFormat.distance(stats.monthlyGroundMeters[month], units), "unit": units.short])
            ]
        } else {
            flourish = .activeDays
            medalNumber = YearReviewFormat.count(stats.activeDays)
            medalCaption = YearReviewCopyKey.transportMedalDays.text()
            medalLines = [
                YearReviewCopyKey.transportMedalDaysLine1.text(),
                YearReviewCopyKey.transportMedalDaysLine2.text(["days": YearReviewFormat.count(stats.activeDays)])
            ]
        }
    }

    /// The mockup's barcode: bar widths from its little generator.
    static func barcode(width: CGFloat, seed: Int = 17) -> [CGRect] {
        var bars: [CGRect] = []
        var random = YearReviewLCG(seed: seed)
        var x: CGFloat = 0
        while x < width {
            let value = random.step()
            let barWidth = CGFloat(2 + value % 5)
            if (value >> 3) % 3 != 0 {
                bars.append(CGRect(x: x, y: 0, width: min(barWidth, width - x), height: 1))
            }
            x += barWidth + 2
        }
        return bars
    }
}

// MARK: - On foot

/// The walking chapter: how far on foot, month by month, and the steps behind it. Apple
/// Health's numbers win when Moves may read them: Health counts every step the phone and
/// watch saw, walks Moves never recorded as trips included.
struct YearReviewFootModel {
    var totalNumber: String
    var totalCaption: String
    var monthHeights: [Double]
    var monthInitials: [String]
    var peakMonth: Int?
    var peakLabel: String
    var monthsLabel: String
    var monthsEmpty: String
    /// Nil without a step count.
    var steps: String?
    var stepsCaption: String
    var averageSteps: String?
    var averageCaption: String
    var bestDaySteps: String?
    var bestDayCaption: String?
    var walkingLine: String?
    var runningLine: String?

    var hasMonths: Bool { peakMonth != nil }

    init(stats: YearReviewStats, units: YearReviewUnits, calendar: Calendar = .current) {
        let health = stats.health
        var months = health?.monthlyMeters ?? stats.footMonthlyMeters
        while months.count < 12 { months.append(0) }
        months = Array(months.prefix(12))
        let total = health?.meters ?? months.reduce(0, +)
        totalNumber = YearReviewFormat.distance(total, units)
        totalCaption = YearReviewCopyKey.footTotalCaption.text(["unitPlural": units.plural])

        let tallest = months.max() ?? 0
        monthHeights = months.map { tallest > 0 ? max($0, 0) / tallest : 0 }
        monthInitials = (0..<12).map { YearReviewFormat.monthInitial($0) }
        if tallest > 0, let index = months.firstIndex(of: tallest) {
            peakMonth = index
            peakLabel = YearReviewCopyKey.footMonthsPeak.text([
                "month": YearReviewFormat.monthName(index),
                "distance": YearReviewFormat.distance(tallest, units),
                "unit": units.short
            ])
        } else {
            peakMonth = nil
            peakLabel = ""
        }
        monthsLabel = YearReviewCopyKey.footMonthsLabel.text()
        monthsEmpty = YearReviewCopyKey.footMonthsEmpty.text()

        stepsCaption = YearReviewCopyKey.footStepsCaption.text()
        averageCaption = YearReviewCopyKey.footAverageCaption.text()
        if let health, health.steps > 0 {
            steps = YearReviewFormat.count(health.steps)
            let days = max(health.daysWithSteps, 1)
            averageSteps = YearReviewFormat.count(Int((Double(health.steps) / Double(days)).rounded()))
            if let day = health.bestDay, health.bestDaySteps > 0 {
                bestDaySteps = YearReviewFormat.count(health.bestDaySteps)
                bestDayCaption = YearReviewCopyKey.footBestCaption.text(
                    ["date": day.formatted(.dateTime.month(.abbreviated).day())])
            }
        } else if let counted = stats.steps, counted.count > 0 {
            steps = YearReviewFormat.count(counted.count)
        }

        let walking = stats.modes.first { $0.id == "walking" }
        if let walking, walking.seconds > 0 {
            walkingLine = YearReviewCopyKey.footWalking.text(["duration": YearReviewFormat.duration(walking.seconds)])
        }
        let running = stats.storyMeters(ofMode: "running")
        if running >= YearReviewFormat.marathonMeters {
            runningLine = YearReviewCopyKey.footRunning.text([
                "distance": YearReviewFormat.distance(running, units), "unit": units.short,
                "times": YearReviewFormat.decimal(running / YearReviewFormat.marathonMeters, places: 1)
            ])
        } else if running > 0 {
            runningLine = YearReviewCopyKey.footRunningShort.text(
                ["distance": YearReviewFormat.distance(running, units), "unit": units.short])
        }
    }
}

// MARK: - Rhythm

struct YearReviewRhythmModel {
    struct ListItem: Identifiable {
        var id: String
        var text: String
        var isDone: Bool
    }

    /// Twelve values, 0...1 against the biggest month.
    var monthHeights: [Double]
    var monthInitials: [String]
    var peakMonth: Int?
    var peakLabel: String
    var monthsLabel: String
    var monthsEmpty: String
    /// Months that get a snow cap: the three tallest that stand above their neighbors.
    var snowCaps: [Int]

    var hasRhythm: Bool
    var busiestHour: Int
    var clockCaption: String
    var weekdayHeights: [Double]
    var weekdayInitials: [String]
    var busiestWeekday: Int
    var busiestShare: String
    var weekLabel: String
    var weekCaption: String

    var streakNumber: String
    var streakDays: Int
    var streakLabel: String
    var activeLine: String
    var activeNumber: String
    var activeWord: String
    var activeShare: Double
    var activeShareText: String
    var streakWord: String
    var streakCaption: String
    /// Without a clock and weekdays: the city with the most days, as a number and words.
    var homeNumber: String?
    var homeLabel: String

    var closerLine1: String
    var closerLine2: String
    var listTitle: String
    var list: [ListItem]

    init(stats: YearReviewStats, units: YearReviewUnits) {
        var months = Array(stats.monthlyGroundMeters.prefix(12))
        while months.count < 12 { months.append(0) }
        let tallest = months.max() ?? 0
        monthHeights = months.map { tallest > 0 ? max($0, 0) / tallest : 0 }
        monthInitials = (0..<12).map { YearReviewFormat.monthInitial($0) }
        peakMonth = stats.storyPeakMonth.flatMap { $0 < 12 ? $0 : nil }
        if let peak = peakMonth {
            peakLabel = YearReviewCopyKey.rhythmMonthsPeak.text([
                "month": YearReviewFormat.monthName(peak),
                "distance": YearReviewFormat.distance(months[peak], units),
                "unit": units.short
            ])
        } else {
            peakLabel = ""
        }
        monthsLabel = YearReviewCopyKey.rhythmMonthsLabel.text(["unitPlural": units.plural])
        monthsEmpty = YearReviewCopyKey.rhythmMonthsEmpty.text()
        let heights = monthHeights
        let peaks = (0..<12).filter { index in
            let left = index > 0 ? heights[index - 1] : 0
            let right = index < 11 ? heights[index + 1] : 0
            return heights[index] >= 0.45 && heights[index] >= left && heights[index] >= right
        }
        snowCaps = Array(peaks.sorted { heights[$0] > heights[$1] }.prefix(3))

        if let rhythm = stats.rhythm, rhythm.hourShares.count == 24, rhythm.weekdayShares.count == 7 {
            hasRhythm = true
            busiestHour = min(max(rhythm.busiestHour, 0), 23)
            clockCaption = YearReviewCopyKey.rhythmClockCaption.text(["range": YearReviewFormat.hourRange(startingAt: busiestHour)])
            let most = rhythm.weekdayShares.max() ?? 0
            weekdayHeights = rhythm.weekdayShares.map { most > 0 ? max($0, 0) / most : 0 }
            busiestWeekday = min(max(rhythm.busiestWeekday, 0), 6)
            let quietest = min(max(rhythm.quietestWeekday, 0), 6)
            busiestShare = YearReviewFormat.percent(rhythm.weekdayShares[busiestWeekday])
            if busiestWeekday == quietest {
                weekCaption = YearReviewCopyKey.rhythmWeekFlat.text()
            } else {
                weekCaption = YearReviewCopyKey.rhythmWeekCaption.text([
                    "busiest": YearReviewFormat.weekdayName(busiestWeekday),
                    "quietest": YearReviewFormat.weekdayName(quietest)
                ])
            }
        } else {
            hasRhythm = false
            busiestHour = 0
            clockCaption = ""
            weekdayHeights = Array(repeating: 0, count: 7)
            busiestWeekday = 0
            busiestShare = ""
            weekCaption = ""
        }
        weekdayInitials = (0..<7).map { YearReviewFormat.weekdayInitial($0) }
        weekLabel = YearReviewCopyKey.rhythmWeekLabel.text()

        streakDays = max(stats.longestStreakDays, 0)
        streakNumber = YearReviewFormat.count(streakDays)
        streakLabel = YearReviewCopyKey.rhythmStreakLabelOne.counted(streakDays)
        activeLine = YearReviewCopyKey.rhythmActiveDaysOne.counted(stats.activeDays, ["days": YearReviewFormat.count(stats.activeDays)])
        activeNumber = YearReviewFormat.count(stats.activeDays)
        activeWord = YearReviewCopyKey.rhythmNoRhythmActiveOne.counted(stats.activeDays)
        let yearDays = max(stats.storyDaysInYear, 1)
        activeShare = min(max(Double(stats.activeDays) / Double(yearDays), 0), 1)
        activeShareText = YearReviewCopyKey.rhythmNoRhythmShare.text(["percent": YearReviewFormat.percent(activeShare)])
        streakWord = YearReviewCopyKey.rhythmNoRhythmStreakOne.counted(streakDays)
        streakCaption = YearReviewCopyKey.rhythmNoRhythmStreakCaption.text()
        if let home = stats.storyCities.first, home.days > 0 {
            homeNumber = YearReviewFormat.count(home.days)
            homeLabel = YearReviewCopyKey.rhythmNoRhythmHomeOne.counted(home.days, ["city": home.name])
        } else {
            homeNumber = nil
            homeLabel = ""
        }

        let nextYear = String(stats.year + 1)
        closerLine1 = YearReviewCopyKey.rhythmCloserLine1.text()
        closerLine2 = YearReviewCopyKey.rhythmCloserLine2.text(["year": nextYear])
        listTitle = YearReviewCopyKey.rhythmListTitle.text(["year": nextYear])
        var items: [ListItem] = []
        let countryCount = stats.countries.count
        if countryCount > 0 {
            items.append(ListItem(
                id: "countries",
                text: YearReviewCopyKey.rhythmListCountriesOne.counted(countryCount, ["count": YearReviewFormat.count(countryCount)]),
                isDone: true))
        }
        items.append(ListItem(
            id: "next", text: YearReviewCopyKey.rhythmListNextCountry.text(["number": YearReviewFormat.count(countryCount + 1)]),
            isDone: false))
        if stats.groundMeters > 0 {
            items.append(ListItem(
                id: "ground",
                text: YearReviewCopyKey.rhythmListBeatGround.text(
                    ["distance": YearReviewFormat.distance(stats.groundMeters, units), "unit": units.short]),
                isDone: false))
        }
        items.append(ListItem(
            id: "streak", text: YearReviewCopyKey.rhythmListBeatStreak.text(["days": YearReviewFormat.count(streakDays + 1)]),
            isDone: false))
        list = Array(items.prefix(4))
    }

    /// A smooth line through the points that never dips under `floor` (the mockup's
    /// Catmull-Rom mountains), as cubic segments: (control1, control2, end) after `start`.
    static func smoothSegments(through points: [CGPoint], floor: CGFloat?) -> [(CGPoint, CGPoint, CGPoint)] {
        guard points.count >= 2 else { return [] }
        var segments: [(CGPoint, CGPoint, CGPoint)] = []
        for index in 0..<(points.count - 1) {
            let p0 = points[max(0, index - 1)]
            let p1 = points[index]
            let p2 = points[index + 1]
            let p3 = points[min(points.count - 1, index + 2)]
            var c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            var c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            if let floor {
                c1.y = min(floor, c1.y)
                c2.y = min(floor, c2.y)
            }
            segments.append((c1, c2, p2))
        }
        return segments
    }
}
