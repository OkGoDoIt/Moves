import Foundation

/// The little vector math the flight video needs: the globe is a unit sphere with north
/// along z and longitude 0 along x.
typealias FlightFilmVector = SIMD3<Double>

enum FlightFilmMath {
    static func dot(_ a: FlightFilmVector, _ b: FlightFilmVector) -> Double { (a * b).sum() }

    static func cross(_ a: FlightFilmVector, _ b: FlightFilmVector) -> FlightFilmVector {
        FlightFilmVector(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }

    static func length(_ a: FlightFilmVector) -> Double { dot(a, a).squareRoot() }

    static func normalized(_ a: FlightFilmVector) -> FlightFilmVector {
        let size = length(a)
        return size > 1e-12 ? a / size : FlightFilmVector(1, 0, 0)
    }

    static func point(latitude: Double, longitude: Double) -> FlightFilmVector {
        let lat = latitude * .pi / 180
        let lon = longitude * .pi / 180
        return FlightFilmVector(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
    }

    static func latitudeLongitude(_ point: FlightFilmVector) -> (latitude: Double, longitude: Double) {
        let unit = normalized(point)
        return (asin(clamp(unit.z, -1, 1)) * 180 / .pi, atan2(unit.y, unit.x) * 180 / .pi)
    }

    /// Radians between two unit vectors.
    static func angle(_ a: FlightFilmVector, _ b: FlightFilmVector) -> Double { acos(clamp(dot(a, b), -1, 1)) }

    /// Along the great circle from `a` to `b`.
    static func slerp(_ a: FlightFilmVector, _ b: FlightFilmVector, _ t: Double) -> FlightFilmVector {
        let w = angle(a, b)
        guard w > 1e-6 else { return a }
        guard w < .pi - 1e-4 else {
            // Opposite points: any great circle will do, so go over the pole side.
            let side = normalized(cross(a, abs(a.z) < 0.9 ? FlightFilmVector(0, 0, 1) : FlightFilmVector(1, 0, 0)))
            let middle = normalized(cross(side, a))
            return t < 0.5 ? slerp(a, middle, t * 2) : slerp(middle, b, t * 2 - 1)
        }
        return (a * sin((1 - t) * w) + b * sin(t * w)) / sin(w)
    }

    static func clamp(_ value: Double, _ low: Double = 0, _ high: Double = 1) -> Double { min(high, max(low, value)) }

    static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    /// 0 before `start`, 1 after `end`, eased in between.
    static func step(_ start: Double, _ end: Double, _ value: Double) -> Double {
        guard end > start else { return value >= end ? 1 : 0 }
        let x = clamp((value - start) / (end - start))
        return x * x * (3 - 2 * x)
    }

    /// The x where `step(0, 1, x)` is `y`.
    static func inverseStep(_ y: Double) -> Double {
        var low = 0.0
        var high = 1.0
        for _ in 0..<30 {
            let middle = (low + high) / 2
            if step(0, 1, middle) < y { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }
}

/// Where each shape puts the globe and the words, in points of a design whose short side
/// is 1080.
struct FlightFilmLayout: Equatable, Sendable {
    var width: Double
    var height: Double
    /// Top of the block of numbers, its scale, and how wide it may be.
    var wordsTop: Double
    var wordsScale: Double
    var wordsWidth: Double
    /// How far the camera's target sits from the middle, as a share of half the width or
    /// height: to the right, and up (opening, following, finale).
    var shiftRight: Double
    var liftOpening: Double
    var lift: Double
    var liftFinale: Double
    /// Closer than the story's camera when the picture is shorter.
    var distanceScale: Double
    /// The globe's radius when all of it shows: finale and opening.
    var finaleRadius: Double
    var openingRadius: Double
    /// Name labels stay between these heights.
    var labelTop: Double
    var labelBottom: Double
    /// Baseline of the big year in the opening, and its middle.
    var titleBaseline: Double
    var titleCenter: Double
    /// The words sit on a shade from the left instead of from below.
    var wordsAtSide = false

    static let margin = 84.0
    /// 40° from top to bottom.
    static let focal = 1 / tan(20 * Double.pi / 180)

    var aspect: Double { width / height }

    /// How far above the surface the camera is when the globe has this radius on screen.
    func distance(radius: Double) -> Double {
        1 / sin(atan(radius / (height / 2) / Self.focal)) - 1
    }

    static func make(_ shape: FlightFilmOptions.Shape) -> FlightFilmLayout {
        switch shape {
        case .story:
            // Instagram and TikTok cover the bottom fifth with their own buttons.
            return FlightFilmLayout(
                width: 1080, height: 1920, wordsTop: 1392, wordsScale: 1, wordsWidth: 912, shiftRight: 0,
                liftOpening: 0.12, lift: 0.22, liftFinale: 0.2, distanceScale: 1, finaleRadius: 465, openingRadius: 400,
                labelTop: 220, labelBottom: 1300, titleBaseline: 1650, titleCenter: 540)
        case .portrait:
            return FlightFilmLayout(
                width: 1080, height: 1350, wordsTop: 960, wordsScale: 0.86, wordsWidth: 912, shiftRight: 0,
                liftOpening: 0.2, lift: 0.3, liftFinale: 0.32, distanceScale: 0.9, finaleRadius: 390, openingRadius: 330,
                labelTop: 60, labelBottom: 900, titleBaseline: 1272, titleCenter: 540)
        case .square:
            return FlightFilmLayout(
                width: 1080, height: 1080, wordsTop: 752, wordsScale: 0.76, wordsWidth: 912, shiftRight: 0,
                liftOpening: 0.24, lift: 0.34, liftFinale: 0.36, distanceScale: 0.85, finaleRadius: 300, openingRadius: 260,
                labelTop: 40, labelBottom: 690, titleBaseline: 1012, titleCenter: 540)
        case .wide:
            return FlightFilmLayout(
                width: 1920, height: 1080, wordsTop: 700, wordsScale: 0.86, wordsWidth: 700, shiftRight: 0.26,
                liftOpening: 0.12, lift: 0.04, liftFinale: 0, distanceScale: 0.85, finaleRadius: 440, openingRadius: 330,
                labelTop: 40, labelBottom: 1000, titleBaseline: 1000, titleCenter: 518, wordsAtSide: true)
        }
    }
}

/// The camera at one moment, and where it puts a point of the globe on the picture.
struct FlightFilmCamera: Equatable, Sendable {
    var position: FlightFilmVector
    var forward: FlightFilmVector
    var right: FlightFilmVector
    var up: FlightFilmVector
    var lift: Double
    /// Above the surface, in globe radii.
    var distance: Double
    var layout: FlightFilmLayout

    /// Looks at `target` on the surface, leaning back from the south by `tilt` so the
    /// horizon comes into the picture.
    init(target: FlightFilmVector, distance: Double, tilt: Double, lift: Double, layout: FlightFilmLayout) {
        typealias M = FlightFilmMath
        let center = M.normalized(target)
        let east = M.normalized(M.cross(FlightFilmVector(0, 0, 1), center))
        let north = M.cross(center, east)
        position = center + center * (distance * cos(tilt)) - north * (distance * sin(tilt))
        forward = M.normalized(center - position)
        right = east
        up = M.cross(right, forward)
        self.lift = lift
        self.distance = distance
        self.layout = layout
    }

    /// Design points, y down. `depth` is the distance along the view.
    func project(_ point: FlightFilmVector) -> (x: Double, y: Double, depth: Double) {
        let offset = point - position
        let depth = max(FlightFilmMath.dot(offset, forward), 1e-6)
        let focal = FlightFilmLayout.focal
        let x = focal * FlightFilmMath.dot(offset, right) / depth / layout.aspect + 1 + layout.shiftRight
        let y = 1 - (focal * FlightFilmMath.dot(offset, up) / depth + lift)
        return (x * layout.width / 2, y * layout.height / 2, depth)
    }

    /// False for a point behind the globe.
    func sees(_ point: FlightFilmVector) -> Bool {
        let offset = position - point
        let direction = FlightFilmMath.normalized(offset)
        let along = FlightFilmMath.dot(point, direction)
        let beyond = FlightFilmMath.dot(point, point) - 1
        if beyond < 0.004 { return FlightFilmMath.dot(FlightFilmMath.normalized(point), direction) > 0 }
        let discriminant = along * along - beyond
        return discriminant < 0 || along > 0
    }

    /// How squarely the surface at `point` faces the camera: 1 below it, 0 at the horizon.
    func facing(_ point: FlightFilmVector) -> Double {
        FlightFilmMath.dot(FlightFilmMath.normalized(position - point), FlightFilmMath.normalized(point))
    }
}
