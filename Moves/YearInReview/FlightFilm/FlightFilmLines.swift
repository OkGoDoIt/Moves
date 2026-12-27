import Foundation

/// One straight piece of a line with round ends, as the graphics chip takes it. Both ends
/// are in design points; the layout matches `Segment` in `FlightFilmShaders`.
struct FlightFilmSegment: Equatable, Sendable {
    /// x and y of the start, then of the end.
    var ends: SIMD4<Float>
    /// Not premultiplied.
    var color: SIMD4<Float>
    var glow: SIMD4<Float>
    /// Half the width, the glow's spread, half the width of the bright core, and its strength.
    var shape: SIMD4<Float>
}

/// Every line of a frame: country outlines, then the routes so far.
///
/// They are drawn as a set where the brightest wins, not on top of one another, so pieces
/// that meet at a corner do not leave a brighter spot there.
struct FlightFilmLines {
    var plan: FlightFilmPlan
    var style: FlightFilmStyle
    /// Country code → outline rings on the globe.
    var outlines: [String: [[FlightFilmVector]]] = [:]

    func segments(at time: Double, camera: FlightFilmCamera) -> [FlightFilmSegment] {
        var result: [FlightFilmSegment] = []
        result.reserveCapacity(4_096)
        if plan.options.lightsUpCountries { addCountries(at: time, camera: camera, to: &result) }
        addRoutes(at: time, camera: camera, to: &result)
        return result
    }

    private func addCountries(at time: Double, camera: FlightFilmCamera, to result: inout [FlightFilmSegment]) {
        for landing in plan.landings {
            let shown = FlightFilmMath.step(landing.time, landing.time + 0.9, time)
            guard shown > 0, let rings = outlines[landing.countryCode] else { continue }
            let flash = exp(-max(0, time - landing.time) * 1.6)
            var color = landing.isHome ? style.home : style.abroad
            // On the neon globe the first long landing gets the year's own color.
            if !landing.isHome, style.routes.count > 1, style.isGlowLight {
                color = color.mixed(with: style.route(at: landing.day, of: plan.daysInYear), 0.6)
            }
            let line = color.opacity(shown * (0.4 + 0.5 * flash))
            let glow = glowColor(color, strength: shown * (0.08 + 0.18 * flash) * (style.isGlowLight ? 1 : 0.5))
            for ring in rings {
                // A few points around it: a large country can start on the far side and end on this one.
                guard stride(from: 0, to: ring.count, by: max(ring.count / 8, 1)).contains(where: { camera.facing(ring[$0]) > -0.35 })
                else { continue }
                addPath(ring, camera: camera, line: line, glow: glow, width: 2.2, spread: 14, core: 0, to: &result)
            }
        }
    }

    /// Route by route: the flight on screen thick and bright over a trace of the way ahead,
    /// the earlier ones thin and dim until the ending shows them all.
    private func addRoutesInTurn(at time: Double, camera: FlightFilmCamera, to result: inout [FlightFilmSegment]) {
        typealias M = FlightFilmMath
        let finale = plan.readout(at: time).finale
        let current = plan.legIndex(at: time)
        for (index, leg) in plan.legs.enumerated() where leg.kind != .hidden && time > leg.start - 0.2 {
            let color = style.route(at: leg.departureDay, of: plan.daysInYear)
            let next = index + 1 < plan.legs.count ? plan.legs[index + 1].start : plan.finaleStart
            // Bright until the next one takes over.
            let heat = (1 - M.step(next - 0.1, next + 0.35, time)) * (1 - finale)
            if leg.kind == .ground {
                guard time > leg.start else { continue }
                let part = index == current ? max(plan.progress(of: leg, at: time), 0.004) : 1
                addPath(arc(leg, to: part), camera: camera, line: color.opacity(M.mix(0.6, 1, heat)), glow: glowColor(color, strength: M.mix(0.1, 0.5, heat)),
                        width: M.mix(style.routeWidth, 6, heat), spread: 12, core: 0, dashes: (4, 13), to: &result)
                continue
            }
            if time < leg.end {
                let ahead = M.step(leg.start - 0.2, leg.start + 0.15, time)
                addPath(arc(leg, to: 1), camera: camera, line: color.opacity(0.42 * ahead), glow: glowColor(color, strength: 0.1 * ahead),
                        width: 3, spread: 10, core: 0, dashes: (3, 14), to: &result)
            }
            guard time > leg.start else { continue }
            let part = index == current ? max(plan.progress(of: leg, at: time), 0.004) : 1
            let rest = M.mix(style.isGlowLight ? 0.5 : 0.62, style.isGlowLight ? 0.72 : 0.86, finale)
            let width = M.mix(M.mix(style.routeWidth * 0.85, style.routeWidth, finale), 11, heat)
            let strength = M.mix(M.mix(0.1, 0.42, finale), 0.85, heat)
            addPath(arc(leg, to: part), camera: camera, line: color.opacity(M.mix(rest, 1, heat)), glow: glowColor(color, strength: strength),
                    width: width, spread: M.mix(14, 24, heat), core: style.isDashed ? 0 : heat, dashes: style.isDashed ? (20, 15) : nil, to: &result)
        }
    }

    private func addRoutes(at time: Double, camera: FlightFilmCamera, to result: inout [FlightFilmSegment]) {
        guard plan.options.layout == .year else { return addRoutesInTurn(at: time, camera: camera, to: &result) }
        let finale = plan.readout(at: time).finale
        let current = plan.legIndex(at: time)
        for (index, leg) in plan.legs.enumerated() where time > leg.start && leg.kind != .hidden {
            let part = index == current ? max(plan.progress(of: leg, at: time), 0.004) : 1
            // White-hot while it is flown, cooling after the landing.
            let isLive = index == current && time <= leg.end
            let heat = (isLive ? 1 : exp(-max(0, time - leg.end) * 1.1)) * (1 - finale)
            let color = style.route(at: leg.departureDay, of: plan.daysInYear)
            let rest = style.isGlowLight ? 0.72 : 0.86
            let width = FlightFilmMath.mix(style.routeWidth, 7, heat)
            let strength = FlightFilmMath.mix(FlightFilmMath.mix(0.15, 0.42, finale), 0.76, heat)
            let dashes: (on: Double, off: Double)? = leg.kind == .ground ? (4, 13) : style.isDashed ? (20, 15) : nil
            addPath(arc(leg, to: part), camera: camera,
                    line: color.opacity(FlightFilmMath.mix(rest, 1, heat)), glow: glowColor(color, strength: strength),
                    width: width, spread: FlightFilmMath.mix(14, 17, heat), core: style.isDashed ? 0 : heat, dashes: dashes, to: &result)
        }
    }

    private func arc(_ leg: FlightFilmPlan.Leg, to part: Double) -> [FlightFilmVector] {
        let count = max(3, Int((110 * leg.angle * part / 1.4).rounded(.up)) + 3)
        return (0...count).map { plan.point(on: leg, part * Double($0) / Double(count)) }
    }

    private func glowColor(_ color: FlightFilmColor, strength: Double) -> FlightFilmColor {
        guard style.glow > 0 else { return color.opacity(0) }
        return (style.glowShade ?? color).opacity(min(strength * style.glow, 1))
    }

    private func addPath(
        _ points: [FlightFilmVector], camera: FlightFilmCamera, line: FlightFilmColor, glow: FlightFilmColor,
        width: Double, spread: Double, core: Double, dashes: (on: Double, off: Double)? = nil,
        to result: inout [FlightFilmSegment]
    ) {
        let color = Self.packed(line)
        let glowing = Self.packed(glow)
        let shape = SIMD4<Float>(Float(width / 2), glow.alpha > 0 ? Float(spread) : 0, Float(width * 0.27), Float(core))
        let reach = 60.0
        var previous: (x: Double, y: Double)?
        var walked = 0.0
        func add(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) {
            result.append(FlightFilmSegment(ends: SIMD4<Float>(Float(a.x), Float(a.y), Float(b.x), Float(b.y)),
                                            color: color, glow: glowing, shape: shape))
        }
        for point in points {
            guard camera.sees(point) else {
                previous = nil
                continue
            }
            let place = camera.project(point)
            let here = (x: place.x, y: place.y)
            defer { previous = here }
            guard let start = previous else { continue }
            let length = ((here.x - start.x) * (here.x - start.x) + (here.y - start.y) * (here.y - start.y)).squareRoot()
            defer { walked += length }
            let isOutside = max(start.x, here.x) < -reach || min(start.x, here.x) > plan.layout.width + reach
                || max(start.y, here.y) < -reach || min(start.y, here.y) > plan.layout.height + reach
            guard !isOutside, length > 0.01 else { continue }
            guard let dashes else {
                add(start, here)
                continue
            }
            let period = dashes.on + dashes.off
            var from = 0.0
            while from < length {
                let phase = (walked + from).truncatingRemainder(dividingBy: period)
                let isOn = phase < dashes.on
                let step = min((isOn ? dashes.on : period) - phase, length - from)
                if isOn {
                    let a = from / length
                    let b = (from + step) / length
                    add((start.x + (here.x - start.x) * a, start.y + (here.y - start.y) * a),
                        (start.x + (here.x - start.x) * b, start.y + (here.y - start.y) * b))
                }
                from += max(step, 0.01)
            }
        }
    }

    private static func packed(_ color: FlightFilmColor) -> SIMD4<Float> {
        SIMD4<Float>(Float(color.red), Float(color.green), Float(color.blue), Float(FlightFilmMath.clamp(color.alpha)))
    }

    /// Outline rings for the globe from longitude and latitude pairs: slivers are dropped,
    /// so a country with thousands of islands costs no more than one without.
    static func outline(polygons: [[[[Double]]]]) -> [[FlightFilmVector]] {
        var rings: [(area: Double, ring: [[Double]])] = []
        for polygon in polygons {
            guard let outer = polygon.first, outer.count >= 4 else { continue }
            var area = 0.0
            var previous = outer[outer.count - 1]
            for point in outer where point.count >= 2 && previous.count >= 2 {
                area += previous[0] * point[1] - point[0] * previous[1]
                previous = point
            }
            rings.append((abs(area) / 2, outer))
        }
        rings.sort { $0.area > $1.area }
        guard let largest = rings.first?.area else { return [] }
        return rings.prefix(14).filter { $0.area >= largest * 0.0008 }.map { entry in
            var points = entry.ring.compactMap { pair -> FlightFilmVector? in
                pair.count >= 2 ? FlightFilmMath.point(latitude: pair[1], longitude: pair[0]) : nil
            }
            if let first = points.first, points.last != first { points.append(first) }
            return points
        }
    }
}
