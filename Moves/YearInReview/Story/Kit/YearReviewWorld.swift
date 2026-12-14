import SwiftUI

/// Country outlines for the story's maps, built once from the borders Moves already
/// bundles (`ExplorationCountryResolver.shared`, Natural Earth). Kept as longitude and
/// latitude so one copy serves a Pacific-centered world, an Atlantic-centered one, a
/// zoomed inset, and a stamp's silhouette.
///
/// Privacy: these maps show country shapes, city dots, and straight flight arcs between
/// the places named in `YearReviewStats`. They never draw a recorded route or a heat map.
struct YearReviewWorld: Sendable {
    struct Ring: Sendable {
        /// x is longitude, y is latitude.
        let points: [CGPoint]
        let minLongitude: CGFloat
        let maxLongitude: CGFloat
        let minLatitude: CGFloat
        let maxLatitude: CGFloat

        init?(points: [CGPoint]) {
            guard points.count >= 3, let first = points.first else { return nil }
            var minX = first.x
            var maxX = first.x
            var minY = first.y
            var maxY = first.y
            for point in points {
                minX = min(minX, point.x)
                maxX = max(maxX, point.x)
                minY = min(minY, point.y)
                maxY = max(maxY, point.y)
            }
            self.points = points
            minLongitude = minX
            maxLongitude = maxX
            minLatitude = minY
            maxLatitude = maxY
        }

        var boxArea: CGFloat { (maxLongitude - minLongitude) * (maxLatitude - minLatitude) }

        var area: CGFloat {
            var sum: CGFloat = 0
            var previous = points[points.count - 1]
            for point in points {
                sum += previous.x * point.y - point.x * previous.y
                previous = point
            }
            return abs(sum) / 2
        }
    }

    struct Country: Sendable {
        /// ISO 3166-1 alpha-2, or the dataset's own code for a disputed sliver.
        let code: String
        /// For the whole world at frame size.
        let coarse: [Ring]
        /// For insets and silhouettes.
        let fine: [Ring]
    }

    enum Detail: Sendable {
        case coarse, fine
    }

    let countries: [Country]

    func country(_ code: String) -> Country? {
        countries.first { $0.code == code }
    }

    // MARK: Loading

    private static let building = Task.detached(priority: .userInitiated) { YearReviewWorld.build() }

    /// Built once per process, off the main actor. Nil when the borders are not bundled.
    static func load() async -> YearReviewWorld? {
        await building.value
    }

    private static func build() -> YearReviewWorld? {
        guard let polygons = ExplorationCountryResolver.shared?.polygonsByCountry() else { return nil }
        var countries: [Country] = []
        countries.reserveCapacity(polygons.count)
        for code in polygons.keys.sorted() {
            // Antarctica is off every map the story draws.
            guard code != "AQ", let pieces = polygons[code] else { continue }
            var coarse: [Ring] = []
            var fine: [Ring] = []
            var largest: Ring?
            for piece in pieces {
                guard let outer = piece.first, outer.count >= 4 else { continue }
                if let ring = Ring(points: thinned(outer, tolerance: 0.07)) {
                    if ring.boxArea > 0.004 { fine.append(ring) }
                    if largest == nil || ring.boxArea > (largest?.boxArea ?? 0) { largest = ring }
                }
                if let ring = Ring(points: thinned(outer, tolerance: 0.4)), ring.boxArea > 0.25 {
                    coarse.append(ring)
                }
            }
            // A country smaller than every threshold still gets its biggest piece.
            if fine.isEmpty, let largest { fine = [largest] }
            if coarse.isEmpty, let largest { coarse = [largest] }
            guard !fine.isEmpty else { continue }
            countries.append(Country(code: code, coarse: coarse, fine: fine))
        }
        return countries.isEmpty ? nil : YearReviewWorld(countries: countries)
    }

    /// Drops points closer than `tolerance` degrees (taxicab) to the last one kept.
    private static func thinned(_ ring: [[Double]], tolerance: Double) -> [CGPoint] {
        var result: [CGPoint] = []
        var lastX = Double.infinity
        var lastY = Double.infinity
        for point in ring where point.count >= 2 {
            let x = point[0]
            let y = point[1]
            if abs(x - lastX) + abs(y - lastY) < tolerance { continue }
            result.append(CGPoint(x: x, y: y))
            lastX = x
            lastY = y
        }
        return result
    }

    // MARK: Drawing

    /// The outlines of the chosen countries in `window`, laid into `rect`.
    /// `only` nil means every country; `except` is left out either way.
    func path(in rect: CGRect, window: YearReviewMapWindow, detail: Detail,
              only: Set<String>? = nil, except: Set<String> = []) -> Path {
        var path = Path()
        let scale = window.scale(in: rect)
        let halfSpan = CGFloat(window.longitudeSpan / 2) + 2
        let halfLatitudes = rect.height / 2 / (scale * CGFloat(YearReviewMapWindow.verticalStretch)) + 2
        let centerLongitude = CGFloat(window.centerLongitude)
        let centerLatitude = CGFloat(window.centerLatitude)
        for country in countries {
            if let only, !only.contains(country.code) { continue }
            if except.contains(country.code) { continue }
            let rings = detail == .coarse ? country.coarse : country.fine
            for ring in rings {
                if ring.minLatitude > centerLatitude + halfLatitudes || ring.maxLatitude < centerLatitude - halfLatitudes { continue }
                // A ring is drawn at every turn of the globe that shows in the window, so
                // a country on the map's seam appears at both edges and none is cut.
                for turn in [-360, 0, 360] {
                    let shift = CGFloat(turn) - centerLongitude
                    if ring.maxLongitude + shift < -halfSpan || ring.minLongitude + shift > halfSpan { continue }
                    var projected: [CGPoint] = []
                    projected.reserveCapacity(ring.points.count)
                    for point in ring.points {
                        projected.append(CGPoint(
                            x: rect.midX + (point.x + shift) * scale,
                            y: rect.midY - (point.y - centerLatitude) * scale * CGFloat(YearReviewMapWindow.verticalStretch)
                        ))
                    }
                    path.addLines(projected)
                    path.closeSubpath()
                }
            }
        }
        return path
    }

    /// One country's main pieces, fitted into `rect` with their true proportions: the
    /// art on a passport stamp. Far-off pieces (Alaska, overseas territories) are left out.
    func silhouette(of code: String, in rect: CGRect) -> Path? {
        guard let country = country(code) else { return nil }
        let rings = country.fine.sorted { $0.area > $1.area }
        guard let main = rings.first else { return nil }
        let mainArea = main.area
        let reachX = (main.maxLongitude - main.minLongitude) * 0.5 + 1
        let reachY = (main.maxLatitude - main.minLatitude) * 0.5 + 1
        let neighborhood = CGRect(
            x: main.minLongitude - reachX,
            y: main.minLatitude - reachY,
            width: main.maxLongitude - main.minLongitude + reachX * 2,
            height: main.maxLatitude - main.minLatitude + reachY * 2
        )
        var kept: [Ring] = [main]
        for ring in rings.dropFirst() where kept.count < 8 {
            let center = CGPoint(x: (ring.minLongitude + ring.maxLongitude) / 2, y: (ring.minLatitude + ring.maxLatitude) / 2)
            if ring.area > mainArea * 0.02, neighborhood.contains(center) { kept.append(ring) }
        }
        let middleLatitude = Double((main.minLatitude + main.maxLatitude) / 2)
        let squeeze = CGFloat(max(cos(middleLatitude * Double.pi / 180), 0.2))
        var minX = CGFloat.infinity
        var maxX = -CGFloat.infinity
        var minY = CGFloat.infinity
        var maxY = -CGFloat.infinity
        for ring in kept {
            minX = min(minX, ring.minLongitude * squeeze)
            maxX = max(maxX, ring.maxLongitude * squeeze)
            minY = min(minY, -ring.maxLatitude)
            maxY = max(maxY, -ring.minLatitude)
        }
        let spanX = max(maxX - minX, 0.0001)
        let spanY = max(maxY - minY, 0.0001)
        let scale = min(rect.width / spanX, rect.height / spanY)
        let offsetX = rect.minX + (rect.width - spanX * scale) / 2
        let offsetY = rect.minY + (rect.height - spanY * scale) / 2
        var path = Path()
        for ring in kept {
            let points = ring.points.map { point in
                CGPoint(x: offsetX + (point.x * squeeze - minX) * scale, y: offsetY + (-point.y - minY) * scale)
            }
            path.addLines(points)
            path.closeSubpath()
        }
        return path
    }
}

/// Which part of the world a map shows: a plain latitude/longitude grid (stretched a
/// little north-south, as the mockups were) centered wherever suits the year.
struct YearReviewMapWindow: Equatable, Sendable {
    /// The mockups' maps were drawn 12% taller than a plain grid; it reads better at this crop.
    static let verticalStretch = 1.12

    var centerLongitude: Double
    var centerLatitude: Double
    /// Degrees of longitude across the full width.
    var longitudeSpan: Double

    static let wholeWorld = YearReviewMapWindow(centerLongitude: 0, centerLatitude: 13, longitudeSpan: 360)

    /// Points per degree of longitude.
    func scale(in rect: CGRect) -> CGFloat {
        rect.width / CGFloat(max(longitudeSpan, 1))
    }

    /// Longitude as degrees east or west of the window's center, -180...180.
    func offset(ofLongitude longitude: Double) -> Double {
        var delta = (longitude - centerLongitude).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }

    func point(latitude: Double, longitude: Double, in rect: CGRect) -> CGPoint {
        let scale = self.scale(in: rect)
        let x = rect.midX + CGFloat(offset(ofLongitude: longitude)) * scale
        let y = rect.midY - CGFloat(latitude - centerLatitude) * scale * CGFloat(Self.verticalStretch)
        return CGPoint(x: x, y: y)
    }

    /// How far in a story map may zoom: a year with flights keeps the look of a world map,
    /// and one spent in one region shows that region instead of a dot on a globe.
    static func storySpan(for stats: YearReviewStats) -> Double {
        stats.storyHasFlights ? 160 : 45
    }

    /// The window that shows all of `places` with room around them. The center longitude
    /// is the one that makes the places span the fewest degrees, so a year between Asia
    /// and America gets a Pacific-centered map and one between Europe and America an
    /// Atlantic-centered one.
    ///
    /// - Parameters:
    ///   - aspect: width over height of the rect the map is drawn in.
    ///   - minimumSpan: never zoom in further than this many degrees of longitude.
    static func fitting(
        _ places: [(latitude: Double, longitude: Double)],
        aspect: Double,
        minimumSpan: Double,
        padding: Double = 1.3,
        maximumSpan: Double = 360
    ) -> YearReviewMapWindow {
        let valid = places.filter { $0.latitude.isFinite && $0.longitude.isFinite }
        guard !valid.isEmpty, aspect > 0 else { return wholeWorld }

        let longitudes = valid.map { normalized($0.longitude) }.sorted()
        var widestGap = longitudes[0] + 360 - longitudes[longitudes.count - 1]
        var arcStart = longitudes[0]
        if longitudes.count > 1 {
            for index in 1..<longitudes.count {
                let gap = longitudes[index] - longitudes[index - 1]
                if gap > widestGap {
                    widestGap = gap
                    arcStart = longitudes[index]
                }
            }
        }
        let arc = 360 - widestGap
        let centerLongitude = normalized(arcStart + arc / 2)

        let latitudes = valid.map(\.latitude)
        let south = latitudes.min() ?? 0
        let north = latitudes.max() ?? 0
        let latitudeSpan = north - south

        var span = max(arc * padding, minimumSpan)
        span = max(span, latitudeSpan * padding * aspect * verticalStretch)
        span = min(max(span, 1), maximumSpan)

        let visibleLatitudes = span / aspect / verticalStretch
        let lowest = -58.0
        let highest = 84.0
        var centerLatitude = (south + north) / 2
        if visibleLatitudes >= highest - lowest {
            centerLatitude = (highest + lowest) / 2
        } else {
            centerLatitude = min(max(centerLatitude, lowest + visibleLatitudes / 2), highest - visibleLatitudes / 2)
        }
        return YearReviewMapWindow(centerLongitude: centerLongitude, centerLatitude: centerLatitude, longitudeSpan: span)
    }

    static func normalized(_ longitude: Double) -> Double {
        var value = longitude.truncatingRemainder(dividingBy: 360)
        if value >= 180 { value -= 360 }
        if value < -180 { value += 360 }
        return value
    }
}

/// Land for a map: the chosen countries' outlines in a window.
struct YearReviewLandShape: Shape {
    var world: YearReviewWorld
    var window: YearReviewMapWindow
    var detail: YearReviewWorld.Detail = .coarse
    var only: Set<String>?
    var except: Set<String> = []

    func path(in rect: CGRect) -> Path {
        world.path(in: rect, window: window, detail: detail, only: only, except: except)
    }
}

/// A country's silhouette for a stamp: the detailed outline from `CountryOutlines.json`
/// (Natural Earth 10m, built by `Scripts/build-country-outlines.py`), else the map
/// borders' rough one, else nothing.
struct YearReviewCountrySilhouette: Shape {
    var world: YearReviewWorld?
    var code: String

    func path(in rect: CGRect) -> Path {
        if let outline = YearReviewCountryOutlines.shared?.outline(code) {
            return outline.path(in: rect)
        }
        return world?.silhouette(of: code, in: rect) ?? Path()
    }

    /// Whether either source has this country.
    static func has(_ code: String, world: YearReviewWorld?) -> Bool {
        YearReviewCountryOutlines.shared?.outline(code) != nil || world?.country(code) != nil
    }
}

/// Stamp outlines, one per country, in a unit box with y growing downward.
final class YearReviewCountryOutlines: Sendable {
    struct Outline: Sendable {
        let width: CGFloat
        let height: CGFloat
        let rings: [[CGPoint]]

        /// Fitted into `rect` without stretching, centered.
        func path(in rect: CGRect) -> Path {
            let scale = min(rect.width / max(width, 0.0001), rect.height / max(height, 0.0001))
            let offsetX = rect.minX + (rect.width - width * scale) / 2
            let offsetY = rect.minY + (rect.height - height * scale) / 2
            var path = Path()
            for ring in rings {
                path.addLines(ring.map { CGPoint(x: offsetX + $0.x * scale, y: offsetY + $0.y * scale) })
                path.closeSubpath()
            }
            return path
        }
    }

    private let outlines: [String: Outline]

    static let shared: YearReviewCountryOutlines? = {
        guard let url = Bundle.main.url(forResource: "CountryOutlines", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        var outlines: [String: Outline] = [:]
        for (code, entry) in file.outlines {
            let rings = entry.rings.compactMap { flat -> [CGPoint]? in
                guard flat.count >= 8 else { return nil }
                return stride(from: 0, to: flat.count - 1, by: 2).map { CGPoint(x: flat[$0], y: flat[$0 + 1]) }
            }
            guard !rings.isEmpty else { continue }
            outlines[code.uppercased()] = Outline(width: entry.w, height: entry.h, rings: rings)
        }
        return outlines.isEmpty ? nil : YearReviewCountryOutlines(outlines: outlines)
    }()

    private init(outlines: [String: Outline]) {
        self.outlines = outlines
    }

    func outline(_ code: String) -> Outline? {
        outlines[code.uppercased()]
    }

    private struct File: Decodable {
        struct Entry: Decodable {
            let w: CGFloat
            let h: CGFloat
            let rings: [[CGFloat]]
        }

        let outlines: [String: Entry]
    }
}

/// A flight drawn as one bowed line between two map points, as the mockups drew them.
struct YearReviewArcShape: Shape {
    var from: CGPoint
    var to: CGPoint
    /// How far the line bows upward, as a share of its length.
    var lift: CGFloat = 0.28

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: from)
        path.addQuadCurve(to: to, control: Self.control(from: from, to: to, lift: lift))
        return path
    }

    static func control(from: CGPoint, to: CGPoint, lift: CGFloat) -> CGPoint {
        let dx = to.x - from.x
        let dy = to.y - from.y
        let length = max(hypot(dx, dy), 0.001)
        var normalX = dy / length
        var normalY = -dx / length
        // Always bow toward the top of the frame.
        if normalY > 0 {
            normalX = -normalX
            normalY = -normalY
        }
        return CGPoint(x: (from.x + to.x) / 2 + normalX * length * lift, y: (from.y + to.y) / 2 + normalY * length * lift)
    }

    /// The point a share `t` of the way along the bow, and the direction of travel there.
    static func point(from: CGPoint, to: CGPoint, lift: CGFloat, at t: CGFloat) -> (point: CGPoint, degrees: Double) {
        let control = Self.control(from: from, to: to, lift: lift)
        let u = 1 - t
        let x = u * u * from.x + 2 * u * t * control.x + t * t * to.x
        let y = u * u * from.y + 2 * u * t * control.y + t * t * to.y
        let tangentX = 2 * u * (control.x - from.x) + 2 * t * (to.x - control.x)
        let tangentY = 2 * u * (control.y - from.y) + 2 * t * (to.y - control.y)
        return (CGPoint(x: x, y: y), Double(atan2(tangentY, tangentX)) * 180 / Double.pi)
    }
}

/// Places labels beside map dots without letting two overlap: the most important first,
/// each tried to the right, left, above, and below its dot, and skipped when none is free.
enum YearReviewLabelPlacer {
    struct Request {
        var id: String
        var anchor: CGPoint
        /// Radius of the dot the label belongs to.
        var radius: CGFloat
        var size: CGSize
    }

    struct Placement {
        var id: String
        /// Center of the label.
        var center: CGPoint
    }

    static func place(_ requests: [Request], in bounds: CGRect, avoiding dots: [CGRect] = [], gap: CGFloat = 6) -> [Placement] {
        var taken: [CGRect] = []
        var result: [Placement] = []
        for request in requests {
            let reach = request.radius + gap
            let halfWidth = request.size.width / 2
            let halfHeight = request.size.height / 2
            let candidates = [
                CGPoint(x: request.anchor.x + reach + halfWidth, y: request.anchor.y),
                CGPoint(x: request.anchor.x - reach - halfWidth, y: request.anchor.y),
                CGPoint(x: request.anchor.x, y: request.anchor.y - reach - halfHeight),
                CGPoint(x: request.anchor.x, y: request.anchor.y + reach + halfHeight),
                CGPoint(x: request.anchor.x + reach * 0.7 + halfWidth, y: request.anchor.y - reach * 0.7 - halfHeight),
                CGPoint(x: request.anchor.x - reach * 0.7 - halfWidth, y: request.anchor.y + reach * 0.7 + halfHeight)
            ]
            for center in candidates {
                let frame = CGRect(x: center.x - halfWidth, y: center.y - halfHeight, width: request.size.width, height: request.size.height)
                guard bounds.contains(frame) else { continue }
                if taken.contains(where: { $0.intersects(frame) }) { continue }
                // Another city's dot under the words is as bad as another label.
                let ownDot = CGRect(x: request.anchor.x - request.radius, y: request.anchor.y - request.radius,
                                    width: request.radius * 2, height: request.radius * 2)
                if dots.contains(where: { $0 != ownDot && $0.intersects(frame.insetBy(dx: 4, dy: 6)) }) { continue }
                taken.append(frame)
                result.append(Placement(id: request.id, center: center))
                break
            }
        }
        return result
    }

    /// A rough width for a handwritten label, good enough to keep labels apart.
    static func estimatedSize(of text: String, fontSize: CGFloat) -> CGSize {
        CGSize(width: CGFloat(text.count) * fontSize * 0.4 + 10, height: fontSize * 0.86)
    }
}
