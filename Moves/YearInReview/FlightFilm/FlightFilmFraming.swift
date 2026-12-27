import CoreGraphics
import Foundation

/// Where "Route by route" puts its words, and the part of the picture they leave to the
/// route, in design points.
struct FlightFilmRouteLayout: Equatable, Sendable {
    /// Baselines of the date, the city, and the codes; a city on two lines moves the codes down.
    var kickerLine: Double
    var cityLine: Double
    var codesLine: Double
    /// Type sizes are for a scale of 1.
    var scale: Double
    /// Words are centered here, or start here when `isLeading`.
    var axis: Double
    var isLeading = false
    var widest: Double
    var numbersTop: Double
    var numbersScale: Double
    /// Both airports of a flight stay in here.
    var clear: CGRect
    /// The globe's radius on screen when the camera is as far away as it goes for a flight.
    var smallestGlobe: Double
    /// The same for the whole-globe camera.
    var wholeGlobe: Double

    static let citySize = 118.0
    static let codeSize = 56.0
    static let kickerSize = 32.0

    static func make(_ options: FlightFilmOptions) -> FlightFilmRouteLayout {
        var route = make(options.shape)
        // The growing list of places stands on the numbers, and the route above the list.
        if !route.isLeading { route.clear.size.height -= FlightFilmPlaceList.tallestLines(options) }
        return route
    }

    private static func make(_ shape: FlightFilmOptions.Shape) -> FlightFilmRouteLayout {
        switch shape {
        case .story:
            // Instagram covers the first 250 points with its own header.
            return FlightFilmRouteLayout(
                kickerLine: 300, cityLine: 424, codesLine: 508, scale: 1, axis: 540, widest: 920, numbersTop: 1392, numbersScale: 1,
                clear: CGRect(x: 120, y: 600, width: 840, height: 710), smallestGlobe: 550, wholeGlobe: 440)
        case .portrait:
            return FlightFilmRouteLayout(
                kickerLine: 84, cityLine: 190, codesLine: 262, scale: 0.86, axis: 540, widest: 920, numbersTop: 984, numbersScale: 0.86,
                clear: CGRect(x: 120, y: 336, width: 840, height: 570), smallestGlobe: 480, wholeGlobe: 350)
        case .square:
            return FlightFilmRouteLayout(
                kickerLine: 66, cityLine: 156, codesLine: 218, scale: 0.74, axis: 540, widest: 920, numbersTop: 790, numbersScale: 0.72,
                clear: CGRect(x: 120, y: 276, width: 840, height: 456), smallestGlobe: 420, wholeGlobe: 290)
        case .wide:
            return FlightFilmRouteLayout(
                kickerLine: 150, cityLine: 262, codesLine: 338, scale: 0.9, axis: FlightFilmLayout.margin, isLeading: true, widest: 660,
                numbersTop: 716, numbersScale: 0.86, clear: CGRect(x: 850, y: 120, width: 940, height: 840), smallestGlobe: 590, wholeGlobe: 440)
        }
    }
}

extension FlightFilmPlan {
    /// The large words over one flight, or over several joined by hidden layovers.
    struct Headline: Equatable, Sendable {
        /// Indices in `legs`.
        var first: Int
        var last: Int
        /// Indices in `places`.
        var from: Int
        var to: Int
        /// `stay` unless the layover is to be named.
        var stop: Leg.Stop
        /// Counted from 1.
        var firstFlight: Int
        var lastFlight: Int
        var day: Double
        /// From the first trace of it to the last: one is gone before the next begins.
        var start: Double
        var end: Double
        var fade: Double

        func opacity(at time: Double) -> Double {
            min(FlightFilmMath.step(start, start + fade, time), 1 - FlightFilmMath.step(end - fade, end, time))
        }
    }

    /// A name needs this long to be read; in a faster video some flights go without.
    static let shortestHeadline = 0.6

    static func headlines(legs: [Leg], options: FlightFilmOptions, opening: Double, finaleStart: Double) -> [Headline] {
        var made: [Headline] = []
        var isOpen = false
        for (index, leg) in legs.enumerated() where leg.kind == .flight {
            if isOpen, let current = made.indices.last {
                made[current].last = index
                made[current].to = leg.to
                made[current].lastFlight = leg.flightsAfter
            } else {
                made.append(Headline(first: index, last: index, from: leg.from, to: leg.to, stop: .stay, firstFlight: leg.flightsAfter,
                                     lastFlight: leg.flightsAfter, day: leg.departureDay, start: leg.start, end: 0, fade: 0))
            }
            isOpen = leg.stop.isShort && options.shortStops == .hide
            if !isOpen, leg.isPassedThrough { made[made.count - 1].stop = leg.stop }
        }
        if (finaleStart - opening) / Double(max(made.count, 1)) < shortestHeadline {
            // The way home between two trips is the first thing to do without.
            var seen: Set<Int> = [legs[0].from]
            made = made.filter { seen.insert($0.to).inserted }
        }
        var kept: [Headline] = []
        for headline in made where headline.start - (kept.last?.start ?? -.infinity) >= shortestHeadline { kept.append(headline) }
        for index in kept.indices {
            if index == 0 { kept[0].start = max(opening - 0.45 * min(opening / 2.6, 1), 0) }
            kept[index].end = index + 1 < kept.count ? kept[index + 1].start : finaleStart
            // Gone with its own flight when what follows has none: a way no recorded flight
            // went, or one that is over too soon to be read.
            let rest = legs[kept[index].last]
            kept[index].end = min(kept[index].end, max(rest.end + rest.hold, kept[index].start + shortestHeadline))
        }
        for index in kept.indices { kept[index].fade = min(0.2, (kept[index].end - kept[index].start) * 0.2) }
        return kept
    }

    /// Seconds of video per flight, the rest after it included.
    var secondsPerFlight: Double { (finaleStart - opening) / Double(max(legs.last?.flightsAfter ?? 1, 1)) }

    func headline(at time: Double) -> Headline? { headlines.last { time >= $0.start && time < $0.end } }
}

/// The camera of "Route by route": it frames each flight and lets the plane cross the
/// picture, instead of traveling with it. Only between two flights does it move, and for a
/// flight too long to frame it turns the globe just as far as it must.
struct FlightFilmFraming {
    private typealias M = FlightFilmMath
    typealias Leg = FlightFilmPlan.Leg
    typealias Sample = FlightFilmPlan.CameraSample

    /// Times the distance may double or halve in a second while flights are shown.
    static let fastestZoom = 1.25
    /// The same for the way in from space and the way out at the end, one steady move each.
    private static let fastestDive = 2.1
    private static let fastestRise = 1.7
    /// Points of the picture the ground may move in a second, averaged over one move.
    private static let fastestGround = 620.0
    /// The Earth pictures are 8,192 pixels around: closer than this many points to each of
    /// them and land is a blur, and the borders no longer lie on the picture's coasts.
    private static let pointsPerPixel = 6.5
    private static let highestLatitude = 62.0
    /// `step` is this much faster in its middle than on average.
    private static let peak = 1.5

    let places: [FlightFilmPlan.Place]
    let layout: FlightFilmLayout
    let route: FlightFilmRouteLayout
    let options: FlightFilmOptions

    private let nearest: Double
    private let farthest: Double
    private let tilt: Double
    private let lift: Double

    init(places: [FlightFilmPlan.Place], layout: FlightFilmLayout, options: FlightFilmOptions) {
        self.places = places
        self.layout = layout
        self.options = options
        route = .make(options)
        lift = 1 - Double(route.clear.midY) / (layout.height / 2)
        let reach = FlightFilmLayout.focal * layout.height / 2
        let blur = reach * 2 * .pi / 8_192 / Self.pointsPerPixel
        switch options.camera {
        case .follow:
            nearest = blur
            farthest = layout.distance(radius: route.smallestGlobe)
            tilt = 0.14
        case .close:
            nearest = blur * 0.85
            farthest = layout.distance(radius: route.smallestGlobe * 1.4)
            tilt = 0.4
        case .wide:
            farthest = layout.distance(radius: route.wholeGlobe)
            nearest = farthest
            tilt = 0.05
        }
    }

    // MARK: Time

    /// How long each flight takes and the rest after it, before any limit on the length.
    func setTimes(of legs: inout [Leg]) {
        let factor = options.pace.factor
        var seen: Set<Int> = [legs[0].from]
        for index in legs.indices {
            let leg = legs[index]
            let isFirstVisit = seen.insert(leg.to).inserted
            if leg.kind == .flight {
                let flying = 1.45 + 0.75 * min(leg.angle / 1.3, 1) + 0.5 * max(leg.angle - 1.3, 0)
                legs[index].end = flying * (leg.repetition > 1 ? 0.88 : 1) * factor
                legs[index].hold = (leg.isPassedThrough ? 0.6 : isFirstVisit ? 0.85 : 0.65) * factor
            } else {
                // Longer over an ocean nobody recorded crossing, where only the camera moves.
                legs[index].end = (0.7 + (leg.kind == .hidden ? 1.1 : 0.5) * min(leg.angle, 1.5)) * factor
                legs[index].hold = 0.05 * factor
            }
        }
        // A hop before or after a long flight gets a little longer when the camera would
        // otherwise have to stay too far away from it.
        let flights = legs.indices.filter { legs[$0].kind == .flight }
        let ideal = flights.map { log(fit(legs[$0])) }
        let spans = transitions(legs, flights)
        let reached = limited(ideal, spans: spans)
        for (place, index) in flights.enumerated() {
            let missing = reached[place] - ideal[place] - log(2)
            guard missing > 0 else { continue }
            let extra = min(missing / (Self.fastestZoom * log(2) / Self.peak), 0.6) * factor
            legs[index].hold += extra
            if place > 0 { legs[flights[place - 1]].hold += extra * 0.5 }
        }
    }

    /// Seconds the camera has between each flight's picture and the next one's.
    private func transitions(_ legs: [Leg], _ flights: [Int]) -> [Double] {
        zip(flights, flights.dropFirst()).map { index, next in
            var span = legs[index].hold * (1 - Self.leaves) + duration(legs[next]) * Self.arrives
            for between in (index + 1)..<next { span += duration(legs[between]) + legs[between].hold }
            return span
        }
    }

    /// Before the clock has run, `end` is how long a leg takes and `start` is 0.
    private func duration(_ leg: Leg) -> Double { leg.end - leg.start }

    /// The camera leaves this far into the rest after a landing, and arrives this far into
    /// the next flight.
    private static let leaves = 0.3
    private static let arrives = 0.6

    /// Farther away where the neighbors are, so no change is faster than `fastestZoom`.
    private func limited(_ distances: [Double], spans: [Double]) -> [Double] {
        var result = distances
        let speed = Self.fastestZoom * log(2) / Self.peak
        for index in result.indices.dropFirst() { result[index] = max(result[index], result[index - 1] - speed * spans[index - 1]) }
        for index in result.indices.dropLast().reversed() { result[index] = max(result[index], result[index + 1] - speed * spans[index]) }
        return result
    }

    /// Neighbors of about the same size are shown at the same size: each flight may be a
    /// third smaller than it could be, to spare the camera a move.
    private func evened(_ distances: [Double]) -> [Double] {
        var result = distances
        let room = log(1.35)
        for _ in 0..<60 {
            for index in result.indices {
                let near = [index - 1, index + 1].filter(result.indices.contains).map { result[$0] }
                guard !near.isEmpty else { continue }
                let middle = near.reduce(0, +) / Double(near.count)
                result[index] = M.clamp(middle * 0.8 + distances[index] * 0.2, distances[index], min(distances[index] + room, max(log(farthest), distances[index])))
            }
        }
        return result
    }

    // MARK: Framing one flight

    private func spots(_ leg: Leg, _ from: Double = 0, _ to: Double = 1) -> [FlightFilmVector] {
        (0...8).map { step in
            let part = M.mix(from, to, Double(step) / 8)
            return M.slerp(places[leg.from].point, places[leg.to].point, part) * (1.002 + leg.height * sin(.pi * part))
        }
    }

    private func box(_ spots: [FlightFilmVector], _ camera: FlightFilmCamera) -> CGRect {
        var low = (x: Double.infinity, y: Double.infinity)
        var high = (x: -Double.infinity, y: -Double.infinity)
        for spot in spots {
            let place = camera.project(spot)
            low = (min(low.x, place.x), min(low.y, place.y))
            high = (max(high.x, place.x), max(high.y, place.y))
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }

    private func camera(_ target: FlightFilmVector, _ distance: Double) -> FlightFilmCamera {
        FlightFilmCamera(target: target, distance: distance, tilt: tilt, lift: lift, layout: layout)
    }

    /// The part of the picture this flight has: a little less under a name so long that it
    /// takes two lines.
    private func clear(_ leg: Leg) -> CGRect {
        guard !route.isLeading, options.placeNames == .city || options.placeNames == .both, places[leg.to].name.count > 17 else { return route.clear }
        let line = 80 * route.scale
        return CGRect(x: route.clear.minX, y: route.clear.minY + line, width: route.clear.width, height: route.clear.height - line)
    }

    /// The target that puts the middle of these spots in the middle of the clear part.
    private func centered(_ spots: [FlightFilmVector], _ distance: Double, _ clear: CGRect) -> FlightFilmVector {
        var place = M.latitudeLongitude(spots.reduce(FlightFilmVector(), +))
        let perPoint = distance / (FlightFilmLayout.focal * layout.height / 2) * 180 / .pi
        for _ in 0..<12 {
            place.latitude = M.clamp(place.latitude, -Self.highestLatitude, Self.highestLatitude)
            let box = box(spots, camera(M.point(latitude: place.latitude, longitude: place.longitude), distance))
            place.latitude -= M.clamp(Double(box.midY - clear.midY) * perPoint * 0.8, -20, 20)
            place.longitude += M.clamp(Double(box.midX - clear.midX) * perPoint * 0.8 / max(cos(place.latitude * .pi / 180), 0.3), -20, 20)
        }
        return M.point(latitude: M.clamp(place.latitude, -Self.highestLatitude, Self.highestLatitude), longitude: place.longitude)
    }

    private func fits(_ spots: [FlightFilmVector], _ distance: Double, _ clear: CGRect) -> Bool {
        let camera = camera(centered(spots, distance, clear), distance)
        return clear.insetBy(dx: -2, dy: -2).contains(box(spots, camera)) && spots.allSatisfy { camera.facing($0) > 0.12 }
    }

    /// The nearest distance that shows both airports, or the farthest allowed.
    private func fit(_ leg: Leg) -> Double {
        let spots = spots(leg)
        let clear = clear(leg)
        var far = log(farthest)
        // The close camera is not after the whole flight, but after a good part of it.
        let closer = options.camera == .close ? 1.45 : 1
        guard fits(spots, farthest * closer, clear) else { return farthest }
        var near = log(nearest)
        guard !fits(spots, nearest * closer, clear) else { return nearest }
        for _ in 0..<14 {
            let middle = (near + far) / 2
            if fits(spots, exp(middle) * closer, clear) { far = middle } else { near = middle }
        }
        return exp(far)
    }

    /// One flight's picture: where the camera looks as it begins and as it lands. The two are
    /// one place when the whole flight fits.
    private struct Shot {
        var leg: Leg
        var distance: Double
        var begin: FlightFilmVector
        var finish: FlightFilmVector
        /// Degrees of longitude to turn, for a flight near a pole: along its own path the
        /// globe would spin under the camera.
        var turn: Double?
    }

    private func shot(_ leg: Leg, _ distance: Double) -> Shot {
        let all = spots(leg)
        let clear = clear(leg)
        guard !fits(all, distance, clear) else {
            let target = centered(all, distance, clear)
            return Shot(leg: leg, distance: distance, begin: target, finish: target, turn: nil)
        }
        var part = 0.05
        var tooMuch = 1.0
        for _ in 0..<12 {
            let middle = (part + tooMuch) / 2
            if fits(spots(leg, 0, middle), distance, clear), fits(spots(leg, 1 - middle, 1), distance, clear) { part = middle } else { tooMuch = middle }
        }
        let begin = centered(spots(leg, 0, part), distance, clear)
        let finish = centered(spots(leg, 1 - part, 1), distance, clear)
        let path = (0...24).map { M.latitudeLongitude(M.slerp(places[leg.from].point, places[leg.to].point, Double($0) / 24)) }
        var turn: Double?
        if path.contains(where: { abs($0.latitude) > Self.highestLatitude }) {
            func short(_ degrees: Double) -> Double { (degrees + 540).truncatingRemainder(dividingBy: 360) - 180 }
            let way = zip(path, path.dropFirst()).reduce(0) { $0 + short($1.1.longitude - $1.0.longitude) }
            var degrees = short(M.latitudeLongitude(finish).longitude - M.latitudeLongitude(begin).longitude)
            if degrees * way < 0, abs(degrees) > 60 { degrees += way > 0 ? 360 : -360 }
            turn = degrees
        }
        return Shot(leg: leg, distance: distance, begin: begin, finish: finish, turn: turn)
    }

    private func look(_ shot: Shot, at time: Double) -> Sample {
        let part = M.step(shot.leg.start, shot.leg.end, time)
        let target: FlightFilmVector
        if let turn = shot.turn {
            let begin = M.latitudeLongitude(shot.begin)
            let finish = M.latitudeLongitude(shot.finish)
            let middle = M.mix(begin.latitude, finish.latitude, part)
            let pole = begin.latitude + finish.latitude < 0 ? -Self.highestLatitude : Self.highestLatitude
            target = M.point(latitude: M.mix(middle, pole, sin(.pi * part)), longitude: begin.longitude + turn * part)
        } else {
            target = M.slerp(shot.begin, shot.finish, part)
        }
        // Never quite still: over the flight and the rest it comes four percent closer.
        let creep = M.clamp((time - shot.leg.start) / max(shot.leg.end + shot.leg.hold - shot.leg.start, 0.01))
        return Sample(target: target, logDistance: log(shot.distance) - 0.04 * creep, tilt: tilt, lift: lift)
    }

    // MARK: The whole way

    func track(
        legs: [Leg], opening: Double, finaleStart: Double, duration: Double,
        finale: (target: FlightFilmVector, distance: Double), samplesPerSecond: Double
    ) -> [Sample] {
        let flights = legs.indices.filter { legs[$0].kind == .flight }
        let average = (finaleStart - opening) / Double(flights.count)
        let start = layout.distance(radius: layout.openingRadius)
        let pullBack = min(3, (duration - finaleStart) * 0.6)

        var distances = evened(flights.map { log(fit(legs[$0])) })
        // The way in from space and the way out again are moves of their own, a little faster.
        let speed = log(2) / Self.peak
        distances[0] = max(distances[0], log(start) - Self.fastestDive * speed * opening)
        distances[distances.count - 1] = max(distances[distances.count - 1], log(finale.distance) - Self.fastestRise * speed * pullBack)
        distances = limited(distances, spans: transitions(legs, flights))
        let shots = zip(flights, distances).map { shot(legs[$0], exp($1)) }
        let moves = zip(shots, shots.dropFirst()).map { shot, next in
            (start: shot.leg.end + shot.leg.hold * Self.leaves, end: next.leg.start + (next.leg.end - next.leg.start) * Self.arrives)
        }
        let rises = moves.indices.map { rise(from: shots[$0], to: shots[$0 + 1], seconds: moves[$0].end - moves[$0].start) }

        let home = M.latitudeLongitude(places[legs[0].from].point)
        let from = M.point(latitude: home.latitude * 0.32, longitude: home.longitude + 62)

        func flying(_ time: Double) -> Sample {
            let index = (moves.lastIndex { time >= $0.start } ?? -1) + 1
            let there = look(shots[index], at: time)
            guard index > 0, time < moves[index - 1].end else { return there }
            let move = moves[index - 1]
            return blend(look(shots[index - 1], at: time), there, M.step(move.start, move.end, time), rises[index - 1])
        }
        func raw(_ time: Double) -> Sample {
            if time < opening {
                let there = flying(time)
                let eased = M.step(0, opening, time)
                return Sample(target: M.slerp(from, there.target, M.step(0, 0.85, time / opening)),
                              logDistance: M.mix(log(start), there.logDistance, eased),
                              tilt: M.mix(0, tilt, eased), lift: M.mix(layout.liftOpening, lift, eased))
            }
            guard time > finaleStart - 0.2 else { return flying(time) }
            let here = flying(time)
            let passed = time - finaleStart + 0.2
            let total = duration - finaleStart
            let eased = M.step(0, pullBack, passed)
            // Turns on past the end, so the last picture is still moving.
            let turn = pow(M.step(0, total + 2.2, passed + 0.4) / M.step(0, total + 2.2, total + 0.6), 1.15) - Self.head(total)
            return Sample(target: M.slerp(here.target, finale.target, M.clamp(turn)),
                          logDistance: M.mix(here.logDistance, log(finale.distance), eased),
                          tilt: M.mix(tilt, 0, eased), lift: M.mix(lift, layout.liftFinale, eased))
        }
        let count = Int((duration * samplesPerSecond).rounded(.up)) + 2
        let samples = (0..<count).map { raw(Double($0) / samplesPerSecond) }
        // Wider in a fast video, where the camera then rests between the routes.
        return FlightFilmPlan.smoothed(samples, spread: M.mix(0.5, 0.16, M.step(0.2, 1.5, average)) * samplesPerSecond)
    }

    /// Where the closing turn stands as it begins, so it starts from a stop.
    private static func head(_ total: Double) -> Double {
        pow(M.step(0, total + 2.2, 0.4) / M.step(0, total + 2.2, total + 0.6), 1.15)
    }

    /// How much farther away the camera goes halfway between two flights that are far apart,
    /// so the ground does not rush by. Nothing for flights that follow on each other.
    private func rise(from a: Shot, to b: Shot, seconds: Double) -> Double {
        let way = acos(M.clamp(M.dot(a.finish, b.begin), -1, 1))
        let points = way * FlightFilmLayout.focal * layout.height / 2 / max(a.distance, b.distance)
        let wanted = log(max(points / (Self.fastestGround * max(seconds, 0.1)), 1))
        return min(wanted, Self.fastestZoom * log(2) * seconds / .pi)
    }

    /// From one picture to the next. The turn keeps step with the distance, so an airport in
    /// both of them slides straight from its one place to its other.
    private func blend(_ a: Sample, _ b: Sample, _ part: Double, _ rise: Double) -> Sample {
        let growth = exp(b.logDistance - a.logDistance)
        let turn = abs(growth - 1) < 0.001 ? part : (pow(growth, part) - 1) / (growth - 1)
        let lifted = rise * pow(sin(.pi * part), 2)
        return Sample(target: M.slerp(a.target, b.target, turn), logDistance: M.mix(a.logDistance, b.logDistance, part) + lifted, tilt: tilt, lift: lift)
    }
}
