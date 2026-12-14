import CoreLocation
import Foundation

/// The world's commercial airports by IATA code, used to place a confirmed flight on the
/// map and to name the ends of a flight the timeline found.
///
/// `Airports.tsv` is cut from OurAirports (public domain,
/// https://davidmegginson.github.io/ourairports-data/airports.csv): rows with an IATA code
/// whose type is `large_airport` or `medium_airport`. Columns, tab separated:
/// code, name, city, country code, latitude, longitude, and a size class (1 a large airport,
/// 2 a medium one with scheduled flights, 3 a medium one without).
struct AirportIndex: Sendable {
    struct Airport: Equatable, Sendable {
        var code: String
        var name: String
        var city: String
        var countryCode: String
        var latitude: Double
        var longitude: Double
        /// 1 large, 2 medium with scheduled flights, 3 medium without.
        var sizeClass: Int

        init(
            code: String,
            name: String,
            city: String,
            countryCode: String,
            latitude: Double,
            longitude: Double,
            sizeClass: Int = 1
        ) {
            self.code = code
            self.name = name
            self.city = city
            self.countryCode = countryCode
            self.latitude = latitude
            self.longitude = longitude
            self.sizeClass = sizeClass
        }

        var coordinate: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }

        /// What to call this end of a flight: the city it serves, else the airport itself.
        var displayName: String {
            city.isEmpty ? name : city
        }
    }

    /// Read once, the first time a flight needs it.
    static let bundled: AirportIndex? = {
        guard let url = Bundle.main.url(forResource: "Airports", withExtension: "tsv"),
              let data = try? Data(contentsOf: url) else { return nil }
        return AirportIndex(tsv: String(decoding: data, as: UTF8.self))
    }()

    let airports: [Airport]
    private let byCode: [String: Int]

    init(airports: [Airport]) {
        self.airports = airports
        var byCode: [String: Int] = [:]
        for (index, airport) in airports.enumerated() where byCode[airport.code] == nil {
            byCode[airport.code] = index
        }
        self.byCode = byCode
    }

    init(tsv: String) {
        var airports: [Airport] = []
        for line in tsv.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count >= 6,
                  let latitude = Double(fields[4]),
                  let longitude = Double(fields[5]) else { continue }
            let code = fields[0].trimmingCharacters(in: .whitespaces).uppercased()
            guard code.count == 3 else { continue }
            var sizeClass = 1
            if fields.count >= 7, let parsed = Int(fields[6]) { sizeClass = parsed }
            airports.append(Airport(
                code: code,
                name: String(fields[1]),
                city: String(fields[2]),
                countryCode: fields[3].uppercased(),
                latitude: latitude,
                longitude: longitude,
                sizeClass: sizeClass
            ))
        }
        self.init(airports: airports)
    }

    var count: Int { airports.count }

    func airport(code: String) -> Airport? {
        let key = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let index = byCode[key] else { return nil }
        return airports[index]
    }

    /// The airport a flight that began or ended at `coordinate` most likely used.
    ///
    /// A trip often starts at the last stay before the airport, not on the runway, so the
    /// nearest strip is not always the answer: a large airport counts as nearer than a
    /// small one the same distance away.
    func nearest(to coordinate: CLLocationCoordinate2D, within meters: Double) -> Airport? {
        let latitudeReach = meters / 111_000 + 0.01
        var best: Airport?
        var bestScore = Double.infinity
        for airport in airports {
            guard abs(airport.latitude - coordinate.latitude) <= latitudeReach else { continue }
            let distance = LocationLogGeometry.distance(from: coordinate, to: airport.coordinate)
            guard distance <= meters else { continue }
            let score = distance * Self.weight(sizeClass: airport.sizeClass) + 1
            if score < bestScore {
                bestScore = score
                best = airport
            }
        }
        return best
    }

    private static func weight(sizeClass: Int) -> Double {
        switch sizeClass {
        case 1: return 1
        case 2: return 2.5
        default: return 6
        }
    }
}
