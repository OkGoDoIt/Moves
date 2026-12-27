import Foundation

// Made-up years for previews, the simulator, and tests. The traveller is invented: a year
// based in Lisbon with a long stretch in Japan. None of it comes from anyone's timeline.

extension YearReviewStats {
    /// A full year: eight countries in three regions, flights, every kind of ground travel.
    static let sample: YearReviewStats = YearReviewSampleBuilder.full()

    /// One country, no flights, no hour-and-weekday frame, no step count.
    static let sampleOneCountry: YearReviewStats = YearReviewSampleBuilder.oneCountry()

    /// Two countries where the first leads in days and cities, with names that test fitting.
    static let sampleLongNames: YearReviewStats = YearReviewSampleBuilder.longNames()

    /// Trips with layovers and stopovers, some in countries never stayed in.
    static let sampleLayovers: YearReviewStats = YearReviewSampleBuilder.layovers()

    /// Ninety flights to forty-six cities.
    static let sampleBusy: YearReviewStats = YearReviewSampleBuilder.busy()

    /// A year with movement but no stay long enough to count a city.
    static let sampleNoCities: YearReviewStats = YearReviewSampleBuilder.noCities()

    /// The full year without the hour-and-weekday numbers.
    static let sampleNoRhythm: YearReviewStats = {
        var stats = YearReviewSampleBuilder.full()
        stats.rhythm = nil
        return stats
    }()

    /// The full year with every flight taken out.
    static let sampleNoFlights: YearReviewStats = {
        var stats = YearReviewSampleBuilder.full()
        stats.air = Air(meters: 0, seconds: 0, deltaFraction: nil, flights: [], isConfirmed: true, topRoute: nil)
        return stats
    }()
}

enum YearReviewSampleBuilder {
    private static let builtAt = Date(timeIntervalSince1970: 1_797_000_000)

    private static func city(_ name: String, _ country: String, _ hours: Double, _ days: Int,
                             _ latitude: Double, _ longitude: Double) -> YearReviewStats.City {
        YearReviewStats.City(
            id: "\(country):\(name)".lowercased(), name: name, countryCode: country, hours: hours, days: days,
            latitude: latitude, longitude: longitude,
            qualifies: hours * 3600 >= YearReviewRules.minimumCityStay, photoAssetIDs: [])
    }

    private static func country(_ code: String, _ name: String, _ days: Int, _ region: String,
                                cities: [YearReviewStats.City], yearDays: Int = 365) -> YearReviewStats.Country {
        let own = cities.filter { $0.countryCode == code }
        return YearReviewStats.Country(
            id: code, name: name, days: days, hours: own.reduce(0) { $0 + $1.hours },
            cityCount: own.filter(\.qualifies).count, shareOfYear: Double(days) / Double(yearDays), region: region)
    }

    private static func airport(_ code: String?, _ name: String, _ latitude: Double, _ longitude: Double,
                                _ country: String) -> YearReviewStats.Endpoint {
        YearReviewStats.Endpoint(code: code, name: name, latitude: latitude, longitude: longitude, countryCode: country)
    }

    private static func mode(_ id: String, _ label: String, _ symbol: String, km: Double, hours: Double,
                             confirmed: Double = 0.4) -> YearReviewStats.Mode {
        YearReviewStats.Mode(id: id, label: label, symbol: symbol, meters: km * 1_000, seconds: hours * 3_600,
                             confirmedFraction: confirmed)
    }

    /// Flights out and back along each leg, in order, starting on `start`.
    private static func flights(_ legs: [(YearReviewStats.Endpoint, YearReviewStats.Endpoint, Int)],
                                source: YearReviewStats.FlightSource) -> [YearReviewStats.Flight] {
        var result: [YearReviewStats.Flight] = []
        var departure = Date(timeIntervalSince1970: 1_768_000_000)
        for (from, to, count) in legs {
            for index in 0..<count {
                let a = index % 2 == 0 ? from : to
                let b = index % 2 == 0 ? to : from
                let meters = YearReviewFormat.meters(from: a, to: b)
                result.append(YearReviewStats.Flight(
                    id: "sample-\(result.count)", departure: departure,
                    arrival: departure.addingTimeInterval(meters / 230 + 2_400),
                    from: a, to: b, meters: meters, flightNumber: nil, source: source))
                departure = departure.addingTimeInterval(9 * 86_400)
            }
        }
        return result
    }

    private static func air(_ flights: [YearReviewStats.Flight], top: YearReviewStats.Route?,
                            delta: Double?, confirmed: Bool) -> YearReviewStats.Air {
        let meters = flights.reduce(0) { $0 + $1.meters }
        let seconds = flights.reduce(0.0) { total, flight in
            total + (flight.arrival.map { $0.timeIntervalSince(flight.departure) } ?? 0)
        }
        return YearReviewStats.Air(meters: meters, seconds: seconds, deltaFraction: delta, flights: flights,
                                   isConfirmed: confirmed, topRoute: top)
    }

    private static func rhythm() -> YearReviewStats.Rhythm {
        let hours: [Double] = [
            0.004, 0.002, 0.001, 0.001, 0.003, 0.012, 0.035, 0.072, 0.104, 0.081, 0.058, 0.052,
            0.061, 0.055, 0.047, 0.049, 0.062, 0.083, 0.088, 0.058, 0.036, 0.021, 0.010, 0.005
        ]
        let weekdays: [Double] = [0.16, 0.13, 0.11, 0.13, 0.12, 0.16, 0.19]
        return YearReviewStats.Rhythm(hourShares: hours, weekdayShares: weekdays, busiestHour: 8,
                                      busiestWeekday: 6, quietestWeekday: 2, coverage: 0.86)
    }

    static func full() -> YearReviewStats {
        let cities: [YearReviewStats.City] = [
            city("Lisbon", "PT", 2_904, 148, 38.72, -9.14), city("Porto", "PT", 190, 11, 41.15, -8.61),
            city("Lagos", "PT", 122, 7, 37.10, -8.67), city("Évora", "PT", 61, 3, 38.57, -7.91),
            city("Coimbra", "PT", 44, 2, 40.21, -8.43), city("Sintra", "PT", 40, 2, 38.80, -9.38),
            city("Braga", "PT", 30, 2, 41.55, -8.42), city("Faro", "PT", 28, 2, 37.02, -7.93),
            city("Aveiro", "PT", 24, 1, 40.64, -8.65), city("Tomar", "PT", 20, 1, 39.60, -8.41),
            city("Óbidos", "PT", 18, 1, 39.36, -9.16), city("Nazaré", "PT", 18, 1, 39.60, -9.07),
            city("Guimarães", "PT", 17, 1, 41.44, -8.29), city("Cascais", "PT", 17, 1, 38.70, -9.42),
            city("Tokyo", "JP", 1_152, 52, 35.68, 139.69), city("Kyoto", "JP", 298, 13, 35.01, 135.77),
            city("Osaka", "JP", 161, 7, 34.69, 135.50), city("Kanazawa", "JP", 92, 4, 36.56, 136.66),
            city("Hiroshima", "JP", 70, 3, 34.39, 132.46), city("Sapporo", "JP", 62, 3, 43.06, 141.35),
            city("Nara", "JP", 44, 2, 34.69, 135.80), city("Nagano", "JP", 41, 2, 36.65, 138.18),
            city("Takayama", "JP", 40, 2, 36.15, 137.25), city("Fukuoka", "JP", 36, 2, 33.59, 130.40),
            city("Hakodate", "JP", 30, 2, 41.77, 140.73), city("Nikko", "JP", 22, 1, 36.72, 139.70),
            city("Kamakura", "JP", 20, 1, 35.32, 139.55), city("Matsumoto", "JP", 20, 1, 36.24, 137.97),
            city("Naoshima", "JP", 18, 1, 34.46, 133.99), city("Onomichi", "JP", 18, 1, 34.41, 133.20),
            city("Beppu", "JP", 18, 1, 33.28, 131.49), city("Kobe", "JP", 17, 1, 34.69, 135.20),
            city("Himeji", "JP", 17, 1, 34.82, 134.69),
            city("Barcelona", "ES", 140, 6, 41.39, 2.17), city("Madrid", "ES", 131, 6, 40.42, -3.70),
            city("Seville", "ES", 96, 5, 37.39, -5.98), city("Granada", "ES", 60, 3, 37.18, -3.60),
            city("Marrakesh", "MA", 141, 6, 31.63, -7.98), city("Essaouira", "MA", 72, 3, 31.51, -9.77),
            city("Fes", "MA", 60, 3, 34.03, -5.00),
            city("Seoul", "KR", 152, 7, 37.57, 126.98), city("Busan", "KR", 44, 2, 35.18, 129.08),
            city("Rome", "IT", 110, 5, 41.90, 12.50), city("Florence", "IT", 48, 2, 43.77, 11.26),
            city("Paris", "FR", 112, 5, 48.86, 2.35),
            city("Reykjavík", "IS", 91, 4, 64.15, -21.94),
            // Passed through: too short to count.
            city("Frankfurt", "DE", 6, 2, 50.11, 8.68), city("Zaragoza", "ES", 3, 1, 41.65, -0.89)
        ]
        let countries: [YearReviewStats.Country] = [
            country("PT", "Portugal", 171, "Europe", cities: cities),
            country("JP", "Japan", 96, "Asia", cities: cities),
            country("ES", "Spain", 22, "Europe", cities: cities),
            country("MA", "Morocco", 12, "Africa", cities: cities),
            country("KR", "South Korea", 9, "Asia", cities: cities),
            country("IT", "Italy", 7, "Europe", cities: cities),
            country("FR", "France", 5, "Europe", cities: cities),
            country("IS", "Iceland", 4, "Europe", cities: cities)
        ]
        let lis = airport("LIS", "Lisbon", 38.77, -9.13, "PT")
        let fra = airport("FRA", "Frankfurt", 50.04, 8.56, "DE")
        let hnd = airport("HND", "Tokyo", 35.55, 139.78, "JP")
        let mad = airport("MAD", "Madrid", 40.49, -3.57, "ES")
        let rak = airport("RAK", "Marrakesh", 31.61, -8.04, "MA")
        let icn = airport("ICN", "Seoul", 37.46, 126.44, "KR")
        let kef = airport("KEF", "Reykjavík", 63.99, -22.61, "IS")
        let fco = airport("FCO", "Rome", 41.80, 12.25, "IT")
        let cdg = airport("CDG", "Paris", 49.01, 2.55, "FR")
        let taken = flights(
            [(lis, fra, 4), (fra, hnd, 4), (lis, mad, 2), (lis, rak, 2), (hnd, icn, 2), (lis, kef, 2), (lis, fco, 2), (lis, cdg, 2)],
            source: .ledger)
        let modes: [YearReviewStats.Mode] = [
            mode("train", "Train", "tram.fill", km: 6_240, hours: 81),
            mode("automotive", "Car", "car.fill", km: 4_180, hours: 122),
            mode("walking", "Walking", "figure.walk", km: 1_310, hours: 312, confirmed: 0.1),
            mode("cycling", "Cycling", "bicycle", km: 420, hours: 28),
            mode("bus", "Bus", "bus.fill", km: 350, hours: 9, confirmed: 1),
            mode("running", "Running", "figure.run", km: 212, hours: 21),
            mode("boat", "Boat", "ferry.fill", km: 96, hours: 6)
        ]
        let unidentified = 640_000.0
        let ground = modes.reduce(0) { $0 + $1.meters } + unidentified
        let monthly: [Double] = [610, 480, 1_020, 1_890, 2_460, 1_310, 720, 590, 1_240, 1_680, 930, 518].map { $0 * 1_000 }
        var stats = YearReviewStats(
            year: 2026,
            builtAt: builtAt,
            activeDays: 318,
            longestStreakDays: 64,
            groundMeters: ground,
            groundSeconds: modes.reduce(0) { $0 + $1.seconds } + 48 * 3_600,
            groundDeltaFraction: 0.23,
            modes: modes,
            unidentifiedMeters: unidentified,
            unidentifiedSeconds: 48 * 3_600,
            air: air(taken, top: YearReviewStats.Route(from: lis, to: fra, count: 4), delta: -0.12, confirmed: true),
            steps: YearReviewStats.Steps(count: 3_912_480, walkingMeters: 2_840_000, since: nil),
            countries: countries,
            cities: cities,
            monthlyGroundMeters: monthly,
            rhythm: rhythm(),
            confidence: YearReviewStats.Confidence(
                identifiedGroundFraction: 1 - unidentified / ground, uncheckedFlightCount: 0,
                ledgerOnlyFlightCount: 0, questionsAnswered: 3, questionsOpen: 0)
        )
        // A layover in Dubai and an afternoon over the border in Gibraltar.
        stats.transitCountries = [
            YearReviewStats.Transit(id: "GI", name: "Gibraltar", hours: 6),
            YearReviewStats.Transit(id: "AE", name: "United Arab Emirates", hours: 0),
        ]
        let foot: [Double] = [92, 70, 101, 140, 168, 120, 84, 66, 118, 152, 88, 62].map { $0 * 1_000 }
        stats.footMonthlyMeters = foot
        stats.health = YearReviewStats.HealthYear(
            monthlyMeters: foot.map { $0 * 1.18 }, monthlySteps: foot.map { $0 * 1.18 / 0.74 },
            steps: Int(foot.reduce(0, +) * 1.18 / 0.74), meters: foot.reduce(0, +) * 1.18,
            daysWithSteps: 344, bestDay: Date(timeIntervalSince1970: 1_778_400_000), bestDaySteps: 41_208)
        return stats
    }

    static func oneCountry() -> YearReviewStats {
        let cities: [YearReviewStats.City] = [
            city("Wellington", "NZ", 6_480, 301, -41.29, 174.78), city("Nelson", "NZ", 212, 10, -41.27, 173.28),
            city("Queenstown", "NZ", 168, 8, -45.03, 168.66), city("Rotorua", "NZ", 70, 3, -38.14, 176.25),
            city("Napier", "NZ", 44, 2, -39.49, 176.92), city("Kaikōura", "NZ", 22, 1, -42.40, 173.68),
            city("Picton", "NZ", 9, 2, -41.29, 174.00)
        ]
        let modes: [YearReviewStats.Mode] = [
            mode("automotive", "Car", "car.fill", km: 3_950, hours: 71),
            mode("walking", "Walking", "figure.walk", km: 905, hours: 214),
            mode("boat", "Boat", "ferry.fill", km: 184, hours: 7)
        ]
        let ground = modes.reduce(0) { $0 + $1.meters }
        return YearReviewStats(
            year: 2026,
            builtAt: builtAt,
            activeDays: 212,
            longestStreakDays: 19,
            groundMeters: ground,
            groundSeconds: modes.reduce(0) { $0 + $1.seconds },
            groundDeltaFraction: nil,
            modes: modes,
            unidentifiedMeters: 0,
            unidentifiedSeconds: 0,
            air: YearReviewStats.Air(meters: 0, seconds: 0, deltaFraction: nil, flights: [], isConfirmed: true, topRoute: nil),
            steps: nil,
            countries: [country("NZ", "New Zealand", 325, "Oceania", cities: cities)],
            cities: cities,
            monthlyGroundMeters: [520, 610, 380, 240, 190, 120, 160, 210, 330, 480, 690, 1_109].map { $0 * 1_000 },
            rhythm: nil,
            confidence: YearReviewStats.Confidence(
                identifiedGroundFraction: 1, uncheckedFlightCount: 0, ledgerOnlyFlightCount: 0,
                questionsAnswered: 0, questionsOpen: 0)
        )
    }

    static func longNames() -> YearReviewStats {
        let cities: [YearReviewStats.City] = [
            city("Llanfairpwllgwyngyll", "GB", 3_100, 140, 53.22, -4.20),
            city("Newcastle upon Tyne", "GB", 410, 19, 54.98, -1.61),
            city("Stratford-upon-Avon", "GB", 96, 4, 52.19, -1.71),
            city("Weston-super-Mare", "GB", 40, 2, 51.35, -2.98),
            city("Berwick-upon-Tweed", "GB", 22, 1, 55.77, -2.01),
            city("San Pedro de Atacama", "CL", 520, 23, -22.91, -68.20),
            city("Santiago de Chile", "CL", 300, 14, -33.45, -70.67),
            city("Puerto Natales", "CL", 96, 4, -51.73, -72.51)
        ]
        let countries: [YearReviewStats.Country] = [
            country("GB", "United Kingdom", 181, "Europe", cities: cities),
            country("CL", "Chile", 41, "South America", cities: cities)
        ]
        let lhr = airport(nil, "London Heathrow", 51.47, -0.45, "GB")
        let scl = airport(nil, "Santiago Arturo Merino Benítez", -33.39, -70.79, "CL")
        let taken = flights([(lhr, scl, 2)], source: .inferred)
        let modes: [YearReviewStats.Mode] = [
            mode("train", "Train", "tram.fill", km: 12_480, hours: 160),
            mode("automotive", "Car", "car.fill", km: 9_950, hours: 190),
            mode("walking", "Walking", "figure.walk", km: 1_204, hours: 290),
            mode("running", "Running", "figure.run", km: 18, hours: 2)
        ]
        let ground = modes.reduce(0) { $0 + $1.meters }
        return YearReviewStats(
            year: 2026,
            builtAt: builtAt,
            activeDays: 1,
            longestStreakDays: 1,
            groundMeters: ground,
            groundSeconds: modes.reduce(0) { $0 + $1.seconds },
            groundDeltaFraction: -0.31,
            modes: modes,
            unidentifiedMeters: 0,
            unidentifiedSeconds: 0,
            air: air(taken, top: YearReviewStats.Route(from: lhr, to: scl, count: 2), delta: nil, confirmed: false),
            steps: YearReviewStats.Steps(count: 1_204_113, walkingMeters: 0, since: Date(timeIntervalSince1970: 1_775_100_000)),
            countries: countries,
            cities: cities,
            monthlyGroundMeters: [4_800, 900, 700, 650, 1_200, 2_100, 1_900, 1_750, 1_600, 2_300, 2_900, 2_852].map { $0 * 1_000 },
            rhythm: YearReviewStats.Rhythm(
                hourShares: Array(repeating: 1.0 / 24.0, count: 24),
                weekdayShares: Array(repeating: 1.0 / 7.0, count: 7),
                busiestHour: 23, busiestWeekday: 0, quietestWeekday: 0, coverage: 0.61),
            confidence: YearReviewStats.Confidence(
                identifiedGroundFraction: 1, uncheckedFlightCount: 2, ledgerOnlyFlightCount: 0,
                questionsAnswered: 0, questionsOpen: 1)
        )
    }

    /// Real airports, invented trips. "12 LIS MAD+2 MEX": on day 12 to Madrid, two hours
    /// there, then on to Mexico City.
    static func itinerary(_ trips: [String]) -> YearReviewStats {
        var stats = full()
        // Every country a trip stops in counts, as if each were a proper stay.
        stats.countries = []
        guard let index = AirportIndex.bundled else { return stats }
        let newYear = Date(timeIntervalSince1970: 1_767_225_600)
        var flights: [YearReviewStats.Flight] = []
        for trip in trips {
            var words = trip.split(separator: " ").map(String.init)
            guard words.count > 2, let day = Double(words.removeFirst()) else { continue }
            var clock = newYear.addingTimeInterval(day * 86_400 + 9 * 3_600)
            for (from, to) in zip(words, words.dropFirst()) {
                let parts = to.split(separator: "+")
                guard let a = index.airport(code: String(from.prefix(3))), let b = index.airport(code: String(to.prefix(3))) else { continue }
                let ends = [a, b].map { airport($0.code, $0.displayName, $0.latitude, $0.longitude, $0.countryCode) }
                let meters = YearReviewFormat.meters(from: ends[0], to: ends[1])
                let arrival = clock.addingTimeInterval(meters / 230 + 2_400)
                flights.append(YearReviewStats.Flight(
                    id: "trip-\(flights.count)", departure: clock, arrival: arrival, from: ends[0], to: ends[1], meters: meters,
                    flightNumber: nil, source: .ledger))
                clock = arrival.addingTimeInterval((parts.count > 1 ? Double(parts[1]) ?? 24 : 24) * 3_600)
            }
        }
        stats.air = air(flights, top: nil, delta: nil, confirmed: true)
        return stats
    }

    static func layovers() -> YearReviewStats {
        itinerary([
            "11 LIS MAD+2 MEX", "24 MEX MAD+3 LIS", "68 LIS IST+3 NRT", "80 HND CTS", "88 CTS HND", "101 HND SIN+9 SYD",
            "118 SYD AKL", "131 AKL DOH+4 LIS", "188 LIS LHR", "195 LGW LIS", "240 LIS JFK", "251 LGA YUL", "262 YUL LIS",
            "322 LIS CDG+2 CPT", "341 CPT LIS",
        ])
    }

    static func busy() -> YearReviewStats {
        let away = ["MAD", "BCN", "CDG", "NCE", "LHR", "EDI", "DUB", "AMS", "BRU", "FRA", "MUC", "BER", "ZRH", "GVA", "VIE", "PRG", "BUD",
                    "WAW", "KRK", "CPH", "OSL", "BGO", "ARN", "HEL", "TLL", "RIX", "VNO", "KEF", "FCO", "MXP", "VCE", "ATH", "SKG", "IST",
                    "SOF", "OTP", "ZAG", "DBV", "LJU", "BEG", "RAK", "CMN", "TUN", "CAI", "MLA", "LCA"]
        return itinerary(away.enumerated().flatMap { ["\(5 + $0.offset * 7) LIS \($0.element)", "\(8 + $0.offset * 7) \($0.element) LIS"] })
    }

    static func noCities() -> YearReviewStats {
        let modes: [YearReviewStats.Mode] = [mode("walking", "Walking", "figure.walk", km: 61, hours: 15)]
        return YearReviewStats(
            year: 2026,
            builtAt: builtAt,
            activeDays: 9,
            longestStreakDays: 3,
            groundMeters: 61_000,
            groundSeconds: 15 * 3_600,
            groundDeltaFraction: nil,
            modes: modes,
            unidentifiedMeters: 0,
            unidentifiedSeconds: 0,
            air: YearReviewStats.Air(meters: 0, seconds: 0, deltaFraction: nil, flights: [], isConfirmed: true, topRoute: nil),
            steps: nil,
            countries: [],
            cities: [],
            monthlyGroundMeters: Array(repeating: 0, count: 11) + [61_000],
            rhythm: nil,
            confidence: YearReviewStats.Confidence(
                identifiedGroundFraction: 1, uncheckedFlightCount: 0, ledgerOnlyFlightCount: 0,
                questionsAnswered: 0, questionsOpen: 0)
        )
    }
}
